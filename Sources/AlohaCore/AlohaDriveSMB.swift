import Foundation
#if canImport(Network)
import Network
#endif

// MARK: - SMB shares (Yingxia `SMB`, Sources/TVCore/SMB.swift, reimplemented)
//
// Yingxia speaks SMB 2.0.2/2.1 through Vendor/SMBClient
// (kishikawakatsumi/SMBClient) and SMB 1 through its own
// `SMB1Client` (SMB.swift:5-10). Aloha takes no third-party
// library, so this file is a minimal SMB2 client of its own over
// `NWConnection`, plus Yingxia's SMB1 client ported at the end
// (SMB1.swift:1-671) asked first, as Yingxia asks
// (SMB.swift:240-258): NetBIOS session framing, NEGOTIATE (2.0.2 and
// 2.1 offered), SESSION_SETUP with SPNEGO/NTLMSSP (NTLMv2; MD4
// written here, HMAC-MD5 over `MD5.digest`), TREE_CONNECT,
// CREATE, QUERY_DIRECTORY (FileIdBothDirectoryInformation),
// READ, QUERY_INFO (FileStandardInformation) and CLOSE. When the
// server requires signing, requests are signed HMAC-SHA256 over
// `SHA256.digest` with the session key, as SMB 2.0.2/2.1 define
// it. The top folder lists the server's shares through IPC$ and
// srvsvc `NetrShareEnum` (DCE/RPC over the named pipe, IOCTL
// FSCTL_PIPE_TRANSCEIVE), as Yingxia's `listShares` did
// (SMB.swift:36-45); if that RPC is refused or unreadable, the
// list fails saying to fill in `smb://host/share` instead of
// pretending there are no shares. Files play through a loopback
// relay in the shape of Yingxia's `SMBRelay` (SMB.swift:330-427):
// a per-launch token path on 127.0.0.1, ranges answered 206,
// bytes read 1 MB at a time.
//
// Stated gaps, not faked: no SMB 3 dialects and no encryption
// (a share that
// requires encryption is refused by the server and reported), no
// Kerberos (NTLM only, so domain accounts sign in as
// `DOMAIN\user`), no DFS referrals, no compounding, no
// multi-channel, server signatures are not verified, and the
// NTLM authenticate carries no MIC. Guest/anonymous is an empty
// user name. Wiring into `AlohaDriveFiles.list`/`link` and the
// Add Server detection order (SMB -> AList -> ... -> WebDAV,
// CloudFilesView.swift:762-800) is the parent's edit in
// AlohaDriveCore.swift; this file only adds `AlohaSMB`.

/// SMB shares in Cloud Files: the file sharing a NAS, a Windows
/// PC or a Mac turns on, at `smb://host/share/folder`. Its top
/// folder lists the server's shares (Yingxia `SMB`, SMB.swift:11).
public actor AlohaSMB {
    public static let shared = AlohaSMB()

    /// An address the viewer typed as `smb://...` or
    /// `\\host\share\folder`, or nil for any other
    /// (SMB.swift:189-195).
    public nonisolated static func address(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("\\\\") { text = "smb:" + text.replacingOccurrences(of: "\\", with: "/") }
        guard text.lowercased().hasPrefix("smb://") else { return nil }
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.union(CharacterSet(charactersIn: "@:[]"))) ?? text
        return URL(string: encoded)
    }

    #if canImport(Network)
    /// One connection per server, account and share; a broken one
    /// is replaced on the next call (SMB.swift:13-15).
    private var connections: [String: AlohaSMBConnection] = [:]
    private var opening: [String: Task<AlohaSMBConnection, Error>] = [:]

    /// The share at an `smb://` address, checked with the account
    /// given. The address's first folder is the share and the rest
    /// is where browsing starts; with no share, browsing starts at
    /// the list of shares. Nil for an address that isn't `smb:`
    /// (SMB.swift:17-27).
    public func probe(_ url: URL, username: String = "", password: String = "") async throws -> AlohaAListServer? {
        guard let (address, root) = Self.split(url), let host = url.host(percentEncoded: false) else { return nil }
        let server = AlohaAListServer(name: host, address: address, root: root,
                                      username: username, password: password, kind: .smb)
        try await check(server)
        return server
    }

    /// Checks a share before it is saved: its first folder lists
    /// with the account given (SMB.swift:29-32).
    public func check(_ server: AlohaAListServer) async throws {
        _ = try await list(server, path: server.root)
    }

    public func list(_ server: AlohaAListServer, path: String) async throws -> [AlohaDriveFile] {
        let folder = AlohaAListServer.folder(path)
        guard let (share, inside) = Self.share(of: folder) else {
            return try await run(server, share: nil) { connection in
                // Disk shares only: not printers, IPC$, or hidden
                // admin shares such as C$. Some servers end names
                // with a NUL (SMB.swift:38-44).
                try await connection.shares().compactMap { share in
                    let name = share.name.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                    guard share.type & 0x0FFF_FFFF == 0, share.type & 0x8000_0000 == 0,
                          !name.isEmpty, !name.hasSuffix("$") else { return nil }
                    return AlohaDriveFile(id: "/" + name, name: name, isFolder: true)
                }
            }
        }
        return try await run(server, share: share) { connection in
            try await connection.list(inside).compactMap { file in
                // "." and "..", and what Finder and Windows keep
                // out of sight (.DS_Store, $RECYCLE.BIN,
                // desktop.ini) (SMB.swift:48-53).
                guard file.name != ".", file.name != "..", !file.name.hasPrefix("."),
                      !file.isHidden, !file.isSystem else { return nil }
                return AlohaDriveFile(id: folder + "/" + file.name, name: file.name,
                                      isFolder: file.isFolder,
                                      size: Int64(clamping: file.size), modified: file.modified)
            }
        }
    }

    /// The file's loopback link and its length (Yingxia
    /// `SMB.source`, SMB.swift:63-68, without the film player's
    /// stream registration).
    public func link(_ server: AlohaAListServer, path: String, name: String) async throws -> AlohaDriveLink {
        let folder = AlohaAListServer.folder(path)
        guard let (share, inside) = Self.share(of: folder), !inside.isEmpty else {
            throw AlohaDriveError.invalidURL
        }
        let size = try await run(server, share: share) { try await $0.size(inside) }
        let url = try await AlohaSMBRelay.shared.address(server: server, path: folder,
                                                         length: Int64(clamping: size), name: name)
        return AlohaDriveLink(url: url, headers: [:], length: Int(clamping: size), name: name)
    }

    /// Up to `length` bytes of the file at `path` from `offset`;
    /// fewer at its end (SMB.swift:70-74). The relay reads through
    /// here.
    func read(_ server: AlohaAListServer, path: String, offset: Int64, length: Int) async throws -> Data {
        guard let (share, inside) = Self.share(of: path), !inside.isEmpty else {
            throw AlohaDriveError.invalidURL
        }
        return try await using(server, share: share) { connection in
            try await connection.run { try await $0.read(inside, offset: UInt64(offset), length: length) }
        }
    }

    private nonisolated func run<T: Sendable>(_ server: AlohaAListServer, share: String?,
                                              _ body: sending @escaping (AlohaSMBConnection) async throws -> T) async throws -> T {
        do {
            return try await using(server, share: share) { connection in
                try await connection.run { try await body($0) }
            }
        } catch {
            throw Self.failure(error, server: server, share: share)
        }
    }

    /// `work` on the share's connection. One kept from earlier
    /// that fails other than by the server's refusal (servers
    /// close sessions idle for some minutes) is replaced, and
    /// `work` tried once more on the new one (SMB.swift:85-96).
    private nonisolated func using<T: Sendable>(_ server: AlohaAListServer, share: String?,
                                                _ work: sending @escaping (AlohaSMBConnection) async throws -> T) async throws -> T {
        let (current, fresh) = try await connection(server, share: share)
        do {
            return try await work(current)
        } catch where !fresh && !Self.refused(error) && !Task.isCancelled {
            return try await work(connection(server, share: share).connection)
        }
    }

    /// The share's connection, and whether it was opened just now
    /// (SMB.swift:104-120).
    private func connection(_ server: AlohaAListServer, share: String?) async throws -> (connection: AlohaSMBConnection, fresh: Bool) {
        let key = [server.address, server.username, server.password, share ?? ""].joined(separator: "\u{1}")
        if let connection = connections[key], !connection.isBroken { return (connection, false) }
        if let task = opening[key] { return (try await task.value, true) }
        let task = Task { try await AlohaSMBConnection.open(server, share: share) }
        opening[key] = task
        defer { opening[key] = nil }
        do {
            let connection = try await task.value
            connections[key] = connection
            return (connection, true)
        } catch {
            throw Self.failure(error, server: server, share: share)
        }
    }

    /// Whether the server answered with a status (a refused
    /// account, a missing file), as opposed to the connection
    /// failing (SMB.swift:123). A deleted session or tree is the
    /// server closing an idle connection, so that one is retried
    /// on a new connection like a dropped socket.
    nonisolated static func refused(_ error: Error) -> Bool {
        // SMB.swift:123: an SMB 1 status counts too, unless the
        // answer didn't read as SMB 1 at all.
        if let status = error as? AlohaSMB1Status { return status != .malformed }
        guard let status = error as? AlohaSMBStatus else { return false }
        let retryable: [UInt32] = [AlohaSMBStatus.userSessionDeleted,
                                   AlohaSMBStatus.networkNameDeleted,
                                   AlohaSMBStatus.connectionDisconnected]
        return !retryable.contains(status.code)
    }

    /// What the viewer is told: a refused account or share in
    /// words, anything else as the network said it
    /// (SMB.swift:144-166, English core copy).
    nonisolated static func failure(_ error: Error, server: AlohaAListServer, share: String?) -> Error {
        let code = (error as? AlohaSMBStatus)?.code
            ?? (error as? AlohaSMB1Status).flatMap { $0 == .malformed ? nil : $0.code }
        guard let code else {
            if error is AlohaDriveError { return error }
            // Nothing listening, no route, no such name, or no
            // answer in time (the connection's watchdog let it go).
            return AlohaDriveError.message(
                "No SMB server answered at \(server.name). Check the address, and that the server has SMB file sharing turned on.")
        }
        switch code {
        case AlohaSMBStatus.logonFailure where !server.username.isEmpty:
            return AlohaDriveError.message("\(server.name) didn't accept the user name and password.")
        case AlohaSMBStatus.logonFailure:
            return AlohaDriveError.signInRequired(server.name)
        case AlohaSMBStatus.accessDenied where server.username.isEmpty:
            return AlohaDriveError.signInRequired(server.name)
        case AlohaSMBStatus.accessDenied:
            return AlohaDriveError.message("This account can't open this folder on \(server.name).")
        case AlohaSMBStatus.badNetworkName:
            return AlohaDriveError.message("\(server.name) has no share named \(share ?? "").")
        case AlohaSMBStatus.objectNameNotFound, AlohaSMBStatus.objectPathNotFound:
            return AlohaDriveError.http(404)
        case AlohaSMBStatus.passwordExpired, AlohaSMBStatus.accountDisabled, AlohaSMBStatus.accountLockedOut:
            return AlohaDriveError.message("\(server.name) didn't accept the user name and password.")
        case AlohaSMBStatus.encryptionRequired:
            return AlohaDriveError.message("\(server.name) requires SMB encryption, which Aloha doesn't speak yet.")
        default:
            return AlohaDriveError.message(
                "\(server.name) refused the request (SMB status 0x\(String(code, radix: 16, uppercase: true))).")
        }
    }

    /// `smb://host[:port]` and the folder browsing starts in, from
    /// an address such as `smb://nas.local/video/films`
    /// (SMB.swift:170-176).
    nonisolated static func split(_ url: URL) -> (address: String, root: String)? {
        guard url.scheme?.lowercased() == "smb", let host = url.host(percentEncoded: false), !host.isEmpty else { return nil }
        let address = "smb://" + (host.contains(":") ? "[\(host)]" : host) + (url.port.map { ":\($0)" } ?? "")
        return (address, AlohaAListServer.folder(url.path(percentEncoded: false)))
    }

    /// The share a path is in and the path inside it ("" for its
    /// top), or nil at the list of shares (SMB.swift:198-203).
    nonisolated static func share(of path: String) -> (share: String, inside: String)? {
        let parts = path.split(separator: "/").map(String.init)
        guard let share = parts.first else { return nil }
        return (share, parts.dropFirst().joined(separator: "/"))
    }
    #else
    // No Network framework (Linux core): the same API, saying so.
    private static var unavailable: AlohaDriveError {
        .message("SMB shares are not available on this platform.")
    }
    public func probe(_ url: URL, username: String = "", password: String = "") async throws -> AlohaAListServer? {
        guard Self.address(url.absoluteString) != nil else { return nil }
        throw Self.unavailable
    }
    public func check(_ server: AlohaAListServer) async throws { throw Self.unavailable }
    public func list(_ server: AlohaAListServer, path: String) async throws -> [AlohaDriveFile] {
        throw Self.unavailable
    }
    public func link(_ server: AlohaAListServer, path: String, name: String) async throws -> AlohaDriveLink {
        throw Self.unavailable
    }
    #endif
}

#if canImport(Network)

// MARK: - Status codes (MS-ERREF NTSTATUS, the ones this client reads)

struct AlohaSMBStatus: Error, Sendable {
    let code: UInt32
    static let success: UInt32 = 0x0000_0000
    static let pending: UInt32 = 0x0000_0103
    static let bufferOverflow: UInt32 = 0x8000_0005
    static let noMoreFiles: UInt32 = 0x8000_0006
    static let invalidHandle: UInt32 = 0xC000_0008
    static let invalidParameter: UInt32 = 0xC000_000D
    static let moreProcessingRequired: UInt32 = 0xC000_0016
    static let endOfFile: UInt32 = 0xC000_0011
    static let accessDenied: UInt32 = 0xC000_0022
    static let objectNameNotFound: UInt32 = 0xC000_0034
    static let objectPathNotFound: UInt32 = 0xC000_003A
    static let sharingViolation: UInt32 = 0xC000_0043
    static let logonFailure: UInt32 = 0xC000_006D
    static let passwordExpired: UInt32 = 0xC000_0071
    static let accountDisabled: UInt32 = 0xC000_0072
    static let notSupported: UInt32 = 0xC000_00BB
    static let badNetworkName: UInt32 = 0xC000_00CC
    static let networkNameDeleted: UInt32 = 0xC000_00C9
    static let fileClosed: UInt32 = 0xC000_0128
    static let userSessionDeleted: UInt32 = 0xC000_0203
    static let accountLockedOut: UInt32 = 0xC000_0234
    static let connectionDisconnected: UInt32 = 0xC000_020C
    static let encryptionRequired: UInt32 = 0xC000_0718
}

/// The socket failed, timed out or closed: not the server's
/// refusal, so the connection is replaced and the call retried.
struct AlohaSMBTransport: Error, Sendable {}

// MARK: - Byte plumbing

struct AlohaSMBWriter {
    private(set) var bytes: [UInt8] = []
    var count: Int { bytes.count }
    mutating func u8(_ value: UInt8) { bytes.append(value) }
    mutating func u16(_ value: UInt16) { bytes += [UInt8(value & 0xFF), UInt8(value >> 8)] }
    mutating func u32(_ value: UInt32) {
        bytes += [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF),
                  UInt8((value >> 16) & 0xFF), UInt8(value >> 24)]
    }
    mutating func u64(_ value: UInt64) { u32(UInt32(value & 0xFFFF_FFFF)); u32(UInt32(value >> 32)) }
    mutating func raw(_ value: [UInt8]) { bytes += value }
    mutating func raw(_ value: Data) { bytes += [UInt8](value) }
    mutating func zeros(_ count: Int) { bytes += [UInt8](repeating: 0, count: count) }
    mutating func utf16(_ text: String) { raw(AlohaSMBText.utf16(text)) }
    mutating func pad4() { while bytes.count % 4 != 0 { bytes.append(0) } }
    var data: Data { Data(bytes) }
}

enum AlohaSMBText {
    static func utf16(_ text: String) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(text.utf16.count * 2)
        for unit in text.utf16 {
            out.append(UInt8(unit & 0xFF))
            out.append(UInt8(unit >> 8))
        }
        return out
    }
    static func string(utf16 bytes: ArraySlice<UInt8>) -> String {
        var units: [UInt16] = []
        var index = bytes.startIndex
        while index + 1 < bytes.endIndex {
            units.append(UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8)
            index += 2
        }
        return String(decoding: units, as: UTF16.self)
    }
}

extension Array where Element == UInt8 {
    func u16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }
    func u32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return UInt32(self[offset]) | UInt32(self[offset + 1]) << 8
            | UInt32(self[offset + 2]) << 16 | UInt32(self[offset + 3]) << 24
    }
    func u64(at offset: Int) -> UInt64? {
        guard let low = u32(at: offset), let high = u32(at: offset + 4) else { return nil }
        return UInt64(low) | UInt64(high) << 32
    }
    func slice(at offset: Int, count length: Int) -> [UInt8]? {
        guard offset >= 0, length >= 0, offset + length <= count else { return nil }
        return Array(self[offset..<(offset + length)])
    }
}

/// Windows FILETIME (100 ns since 1601) as a date; 0 is none.
func alohaSMBDate(_ fileTime: UInt64) -> Date? {
    guard fileTime > 0 else { return nil }
    return Date(timeIntervalSince1970: Double(fileTime) / 10_000_000 - 11_644_473_600)
}

func alohaSMBFileTimeNow() -> UInt64 {
    UInt64(max(0, Date().timeIntervalSince1970 + 11_644_473_600) * 10_000_000)
}

func alohaSMBRandomBytes(_ count: Int) -> [UInt8] {
    var generator = SystemRandomNumberGenerator()
    var out: [UInt8] = []
    out.reserveCapacity(count)
    for _ in 0..<count { out.append(UInt8.random(in: 0...255, using: &generator)) }
    return out
}

// MARK: - MD4 (RFC 1320) and HMAC, for NTLMv2 and signing

enum AlohaSMBMD4 {
    static func digest(_ data: Data) -> [UInt8] {
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 0, through: 56, by: 8) {
            message.append(UInt8((bitLength >> UInt64(shift)) & 0xFF))
        }
        func rol(_ value: UInt32, _ bits: UInt32) -> UInt32 { (value << bits) | (value >> (32 - bits)) }
        var a: UInt32 = 0x6745_2301, b: UInt32 = 0xEFCD_AB89, c: UInt32 = 0x98BA_DCFE, d: UInt32 = 0x1032_5476
        for chunkStart in stride(from: 0, to: message.count, by: 64) {
            var x = [UInt32](repeating: 0, count: 16)
            for i in 0..<16 {
                let j = chunkStart + i * 4
                x[i] = UInt32(message[j]) | UInt32(message[j + 1]) << 8
                    | UInt32(message[j + 2]) << 16 | UInt32(message[j + 3]) << 24
            }
            let (aa, bb, cc, dd) = (a, b, c, d)
            // Round 1: F, shifts 3/7/11/19, words in order.
            let s1: [UInt32] = [3, 7, 11, 19]
            for i in 0..<16 {
                let f = (b & c) | (~b & d)
                a = rol(a &+ f &+ x[i], s1[i % 4])
                (a, b, c, d) = (d, a, b, c)
            }
            // Round 2: G, shifts 3/5/9/13, words by columns.
            let s2: [UInt32] = [3, 5, 9, 13]
            for i in 0..<16 {
                let k = (i % 4) * 4 + i / 4
                let g = (b & c) | (b & d) | (c & d)
                a = rol(a &+ g &+ x[k] &+ 0x5A82_7999, s2[i % 4])
                (a, b, c, d) = (d, a, b, c)
            }
            // Round 3: H, shifts 3/9/11/15, words bit-reversed.
            let order = [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15]
            let s3: [UInt32] = [3, 9, 11, 15]
            for i in 0..<16 {
                let h = b ^ c ^ d
                a = rol(a &+ h &+ x[order[i]] &+ 0x6ED9_EBA1, s3[i % 4])
                (a, b, c, d) = (d, a, b, c)
            }
            a &+= aa; b &+= bb; c &+= cc; d &+= dd
        }
        let words: [UInt32] = [a, b, c, d]
        var out: [UInt8] = []
        out.reserveCapacity(16)
        for word in words {
            out.append(UInt8(word & 0xFF))
            out.append(UInt8((word >> 8) & 0xFF))
            out.append(UInt8((word >> 16) & 0xFF))
            out.append(UInt8(word >> 24))
        }
        return out
    }
}

enum AlohaSMBHMAC {
    static func md5(key: [UInt8], message: [UInt8]) -> [UInt8] {
        hmac(key: key, message: message) { MD5.digest(Data($0)) }
    }
    static func sha256(key: [UInt8], message: [UInt8]) -> [UInt8] {
        hmac(key: key, message: message) { SHA256.digest(Data($0)) }
    }
    private static func hmac(key: [UInt8], message: [UInt8],
                             digest: ([UInt8]) -> [UInt8]) -> [UInt8] {
        var key = key
        if key.count > 64 { key = digest(key) }
        key += [UInt8](repeating: 0, count: 64 - key.count)
        let innerPad: [UInt8] = key.map { (byte: UInt8) -> UInt8 in byte ^ 0x36 }
        let inner = digest(innerPad + message)
        let outerPad: [UInt8] = key.map { (byte: UInt8) -> UInt8 in byte ^ 0x5C }
        return digest(outerPad + inner)
    }
}

// MARK: - SPNEGO wrapping (RFC 4178, DER) for the NTLMSSP tokens

enum AlohaSMBSPNEGO {
    // OID 1.3.6.1.5.5.2 (SPNEGO) and 1.3.6.1.4.1.311.2.2.10 (NTLMSSP).
    private static let spnegoOID: [UInt8] = [0x2B, 0x06, 0x01, 0x05, 0x05, 0x02]
    private static let ntlmOID: [UInt8] = [0x2B, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x02, 0x0A]

    private static func tlv(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        var out = [tag]
        if content.count < 0x80 {
            out.append(UInt8(content.count))
        } else if content.count < 0x100 {
            out += [0x81, UInt8(content.count)]
        } else {
            out += [0x82, UInt8(content.count >> 8), UInt8(content.count & 0xFF)]
        }
        return out + content
    }

    /// NegTokenInit offering NTLMSSP, carrying the negotiate token.
    static func negTokenInit(_ token: [UInt8]) -> [UInt8] {
        let mechTypes = tlv(0xA0, tlv(0x30, tlv(0x06, ntlmOID)))
        let mechToken = tlv(0xA2, tlv(0x04, token))
        return tlv(0x60, tlv(0x06, spnegoOID) + tlv(0xA0, tlv(0x30, mechTypes + mechToken)))
    }

    /// NegTokenResp carrying the authenticate token.
    static func negTokenResp(_ token: [UInt8]) -> [UInt8] {
        tlv(0xA1, tlv(0x30, tlv(0xA2, tlv(0x04, token))))
    }

    /// The NTLMSSP token inside a NegTokenResp (or a bare token,
    /// as some servers send): found by its signature rather than
    /// by walking the DER.
    static func ntlmToken(in buffer: [UInt8]) -> [UInt8]? {
        let signature = [UInt8]("NTLMSSP\0".utf8)
        guard buffer.count >= signature.count else { return nil }
        for start in 0...(buffer.count - signature.count)
        where Array(buffer[start..<(start + signature.count)]) == signature {
            return Array(buffer[start...])
        }
        return nil
    }
}

// MARK: - NTLMSSP (MS-NLMP), NTLMv2 only

enum AlohaSMBNTLM {
    // UNICODE | REQUEST_TARGET | NTLM | EXTENDED_SESSIONSECURITY |
    // TARGET_INFO | VERSION | 128 | 56. No SIGN/SEAL/KEY_EXCH: the
    // exported session key is then the session base key, which is
    // the SMB2 signing key for 2.0.2/2.1.
    static let flags: UInt32 = 0xA288_0205
    // Version 6.1 build 7601, revision 15.
    private static let version: [UInt8] = [6, 1, 0xB1, 0x1D, 0, 0, 0, 15]

    static func negotiateMessage() -> [UInt8] {
        var writer = AlohaSMBWriter()
        writer.raw([UInt8]("NTLMSSP\0".utf8))
        writer.u32(1)                 // MessageType: negotiate
        writer.u32(flags)
        writer.u16(0); writer.u16(0); writer.u32(40)   // DomainName fields (empty)
        writer.u16(0); writer.u16(0); writer.u32(40)   // Workstation fields (empty)
        writer.raw(version)
        return writer.bytes
    }

    struct Challenge {
        let serverChallenge: [UInt8]
        let targetName: String
        let targetInfo: [UInt8]
        let timestamp: UInt64?
    }

    static func parseChallenge(_ token: [UInt8]) -> Challenge? {
        guard token.count >= 56, token.u32(at: 8) == 2,
              let challenge = token.slice(at: 24, count: 8) else { return nil }
        func fields(at offset: Int) -> [UInt8] {
            guard let length = token.u16(at: offset),
                  let start = token.u32(at: offset + 4),
                  let value = token.slice(at: Int(start), count: Int(length)) else { return [] }
            return value
        }
        let targetName = AlohaSMBText.string(utf16: fields(at: 12)[...])
        let targetInfo = fields(at: 40)
        // The server's timestamp AV pair, when it sends one: the
        // authenticate temp carries it back.
        var timestamp: UInt64?
        var index = 0
        while index + 4 <= targetInfo.count,
              let id = targetInfo.u16(at: index), let length = targetInfo.u16(at: index + 2) {
            if id == 0 { break }
            if id == 7 { timestamp = targetInfo.u64(at: index + 4) }
            index += 4 + Int(length)
        }
        return Challenge(serverChallenge: challenge, targetName: targetName,
                         targetInfo: targetInfo, timestamp: timestamp)
    }

    /// The authenticate message and the session base key (nil for
    /// guest/anonymous: an empty user name, empty responses).
    static func authenticateMessage(user: String, domain: String, password: String,
                                    challenge: Challenge) -> (message: [UInt8], sessionKey: [UInt8]?) {
        let anonymous = user.isEmpty
        var lmResponse: [UInt8] = [0]
        var ntResponse: [UInt8] = []
        var sessionKey: [UInt8]?
        if !anonymous {
            let ntHash = AlohaSMBMD4.digest(Data(AlohaSMBText.utf16(password)))
            let responseKey = AlohaSMBHMAC.md5(
                key: ntHash,
                message: AlohaSMBText.utf16(user.uppercased() + domain))
            let clientChallenge = alohaSMBRandomBytes(8)
            var temp = AlohaSMBWriter()
            temp.u8(1); temp.u8(1); temp.u16(0); temp.u32(0)      // RespType, HiRespType, reserved
            temp.u64(challenge.timestamp ?? alohaSMBFileTimeNow())
            temp.raw(clientChallenge)
            temp.u32(0)                                            // reserved
            temp.raw(challenge.targetInfo)
            temp.u32(0)                                            // reserved
            let proof = AlohaSMBHMAC.md5(key: responseKey,
                                         message: challenge.serverChallenge + temp.bytes)
            ntResponse = proof + temp.bytes
            lmResponse = AlohaSMBHMAC.md5(key: responseKey,
                                          message: challenge.serverChallenge + clientChallenge)
                + clientChallenge
            sessionKey = AlohaSMBHMAC.md5(key: responseKey, message: proof)
        }
        let domainBytes = AlohaSMBText.utf16(anonymous ? "" : domain)
        let userBytes = AlohaSMBText.utf16(user)
        var writer = AlohaSMBWriter()
        writer.raw([UInt8]("NTLMSSP\0".utf8))
        writer.u32(3)                 // MessageType: authenticate
        var offset = 72               // fixed part, version included; no MIC
        func fields(_ value: [UInt8]) {
            writer.u16(UInt16(value.count)); writer.u16(UInt16(value.count)); writer.u32(UInt32(offset))
            offset += value.count
        }
        fields(lmResponse)
        fields(ntResponse)
        fields(domainBytes)
        fields(userBytes)
        fields([])                    // Workstation
        fields([])                    // EncryptedRandomSessionKey (no key exchange)
        writer.u32(flags)
        writer.raw(version)
        writer.raw(lmResponse); writer.raw(ntResponse)
        writer.raw(domainBytes); writer.raw(userBytes)
        return (writer.bytes, sessionKey)
    }
}

// MARK: - One signed-in connection to a share (or IPC$ for its list)
//
// Its session numbers messages as it makes them, so calls take
// turns on a semaphore. A call that hangs (a NAS gone to sleep)
// is cut off by a watchdog and the connection let go
// (SMB.swift:230-276, the SMBConnection shape).

struct AlohaSMBEntry: Sendable {
    let name: String
    let isFolder: Bool
    let isHidden: Bool
    let isSystem: Bool
    let size: UInt64
    let modified: Date?
}

final class AlohaSMBConnection: @unchecked Sendable {
    private let turn = AlohaSMBSemaphore(value: 1)
    private let lock = NSLock()
    private var broken = false
    var isBroken: Bool { lock.withLock { broken } }

    private let host: String
    private let port: Int
    private let share: String?
    /// Set when the server answered in SMB 1: every call then
    /// goes to the SMB 1 client instead of the SMB 2 state below.
    private var smb1: AlohaSMB1Client?
    /// Servers that answered in SMB 2, asked in it straight away
    /// from then on (SMB.swift:236).
    private static let speakSMB2Lock = NSLock()
    nonisolated(unsafe) private static var speakSMB2: Set<String> = []
    private var socket: NWConnection?
    private var received = Data()
    private var messageId: UInt64 = 0
    private var sessionId: UInt64 = 0
    private var treeId: UInt32 = 0
    private var dialect: UInt16 = 0
    private var securityMode: UInt16 = 0
    private var maxReadSize: UInt32 = 65_536
    private var signingKey: [UInt8]?
    /// Files open for reading, newest last: a song's reads keep
    /// its handle instead of opening it per read (SMB.swift:284).
    private var readers: [(path: String, fileId: [UInt8])] = []

    private init(host: String, port: Int, share: String?) {
        self.host = host; self.port = port; self.share = share
    }

    static func open(_ server: AlohaAListServer, share: String?) async throws -> AlohaSMBConnection {
        guard let url = URL(string: server.address),
              let host = url.host(percentEncoded: false), !host.isEmpty else {
            throw AlohaDriveError.invalidURL
        }
        let port = url.port ?? 445
        guard (1...65_535).contains(port) else { throw AlohaDriveError.invalidURL }
        // DOMAIN\user, as Windows takes it (SMB.swift:246-250).
        let parts = server.username.split(separator: "\\", maxSplits: 1).map(String.init)
        let (domain, user) = parts.count == 2 ? (parts[0], parts[1]) : (nil, server.username)
        let connection = AlohaSMBConnection(host: host, port: port, share: share)
        do {
            // Asked in SMB 1 first, offering SMB 2 as well, as
            // Windows asks: a server that answers in SMB 2 is
            // signed in to with the SMB 2 client instead
            // (SMB.swift:240-258).
            let knownSMB2 = Self.speakSMB2Lock.withLock { Self.speakSMB2.contains(server.address) }
            if !knownSMB2 {
                let client = AlohaSMB1Client(host: host, port: port)
                let signedIn = try await connection.run(timeout: .seconds(15)) { _ in
                    try await client.login(user: user.isEmpty ? nil : user,
                                           password: user.isEmpty ? nil : server.password,
                                           domain: domain, share: share)
                }
                if signedIn {
                    connection.smb1 = client
                    return connection
                }
                Self.speakSMB2Lock.withLock { _ = Self.speakSMB2.insert(server.address) }
            }
            _ = try await connection.run(timeout: .seconds(15)) { connection in
                try await connection.handshake(serverName: server.name, user: user,
                                               password: user.isEmpty ? "" : server.password,
                                               domain: domain)
            }
        } catch {
            connection.breakOff()
            throw error
        }
        return connection
    }

    /// Runs `body` when no other call is using the connection. A
    /// failure other than the server's refusal (a dropped or
    /// timed-out connection) breaks it for good (SMB.swift:259-276).
    func run<T>(timeout: Duration = .seconds(30),
                _ body: (AlohaSMBConnection) async throws -> T) async throws -> T {
        await turn.wait()
        let watchdog = Task { [self] in
            try await Task.sleep(for: timeout)
            breakOff()
        }
        do {
            guard !isBroken else { throw AlohaSMBTransport() }
            let value = try await body(self)
            watchdog.cancel()
            await turn.signal()
            return value
        } catch {
            watchdog.cancel()
            if !AlohaSMB.refused(error) { breakOff() }
            await turn.signal()
            throw error
        }
    }

    private func breakOff() {
        lock.withLock { broken = true }
        socket?.cancel()
        smb1?.disconnect()
    }

    // MARK: Handshake: negotiate, session setup, tree connect

    private func handshake(serverName: String, user: String, password: String,
                           domain: String?) async throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            throw AlohaDriveError.invalidURL
        }
        let socket = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: .tcp)
        self.socket = socket
        let ready = AlohaSMBOneShot<Bool>()
        socket.stateUpdateHandler = { state in
            switch state {
            case .ready: ready.resume(.success(true))
            case .failed, .cancelled: ready.resume(.failure(AlohaSMBTransport()))
            default: break
            }
        }
        socket.start(queue: .global(qos: .userInitiated))
        try await ready.value()

        // NEGOTIATE, offering SMB 2.0.2 and 2.1.
        var negotiate = AlohaSMBWriter()
        negotiate.u16(36)             // StructureSize
        negotiate.u16(2)              // DialectCount
        negotiate.u16(1)              // SecurityMode: signing enabled
        negotiate.u16(0)              // Reserved
        negotiate.u32(0)              // Capabilities
        negotiate.raw(alohaSMBRandomBytes(16))   // ClientGuid
        negotiate.u64(0)              // ClientStartTime
        negotiate.u16(0x0202); negotiate.u16(0x0210)
        let negotiated = try await request(command: 0, body: negotiate.bytes)
        let body = negotiated.body
        guard body.count >= 64, body.u16(at: 0) == 65,
              let mode = body.u16(at: 2), let revision = body.u16(at: 4) else {
            throw AlohaSMBTransport()
        }
        guard revision == 0x0202 || revision == 0x0210 else {
            throw AlohaDriveError.message(
                "\(serverName) doesn't speak SMB 2.0.2 or 2.1, which is all Aloha speaks yet.")
        }
        dialect = revision
        securityMode = mode
        maxReadSize = max(8_192, body.u32(at: 32) ?? 65_536)

        // SESSION_SETUP, first leg: SPNEGO NegTokenInit with the
        // NTLMSSP negotiate token.
        var setup = AlohaSMBWriter()
        let initToken = AlohaSMBSPNEGO.negTokenInit(AlohaSMBNTLM.negotiateMessage())
        setup.u16(25); setup.u8(0); setup.u8(1)       // StructureSize, Flags, SecurityMode
        setup.u32(0); setup.u32(0)                    // Capabilities, Channel
        setup.u16(88); setup.u16(UInt16(initToken.count))
        setup.u64(0)                                  // PreviousSessionId
        setup.raw(initToken)
        let challengeResponse = try await request(
            command: 1, body: setup.bytes,
            allowing: [AlohaSMBStatus.moreProcessingRequired])
        sessionId = challengeResponse.sessionId
        if challengeResponse.status == AlohaSMBStatus.success {
            // Signed in in one leg (a guest-mapped server): no
            // session key, so nothing is signed.
            signingKey = nil
        } else {
            guard let buffer = Self.securityBuffer(challengeResponse),
                  let token = AlohaSMBSPNEGO.ntlmToken(in: buffer),
                  let challenge = AlohaSMBNTLM.parseChallenge(token) else {
                throw AlohaSMBTransport()
            }
            // The domain signed in to: DOMAIN\user as given, else
            // the server's own target name (its workgroup or
            // computer name), else empty. A user@domain name is
            // sent whole with no domain.
            let signInDomain = domain ?? (user.contains("@") ? "" : challenge.targetName)
            let (message, key) = AlohaSMBNTLM.authenticateMessage(
                user: user, domain: signInDomain, password: password, challenge: challenge)
            // Set before the request so a server that requires
            // signing gets this leg signed too.
            signingKey = key
            let respToken = AlohaSMBSPNEGO.negTokenResp(message)
            var authenticate = AlohaSMBWriter()
            authenticate.u16(25); authenticate.u8(0); authenticate.u8(1)
            authenticate.u32(0); authenticate.u32(0)
            authenticate.u16(88); authenticate.u16(UInt16(respToken.count))
            authenticate.u64(0)
            authenticate.raw(respToken)
            let established = try await request(command: 1, body: authenticate.bytes)
            sessionId = established.sessionId
            // A guest or null session has no signing, even when
            // the server requires it of signed-in sessions.
            let sessionFlags = established.body.u16(at: 2) ?? 0
            if sessionFlags & 0x0003 != 0 { signingKey = nil }
        }

        // TREE_CONNECT to the share, or IPC$ for the list of shares.
        let tree = share ?? "IPC$"
        let path = AlohaSMBText.utf16("\\\\\(host)\\\(tree)")
        var connect = AlohaSMBWriter()
        connect.u16(9); connect.u16(0)                // StructureSize, Flags
        connect.u16(72); connect.u16(UInt16(path.count))
        connect.raw(path)
        let connected = try await request(command: 3, body: connect.bytes)
        treeId = connected.treeId
    }

    private static func securityBuffer(_ response: Response) -> [UInt8]? {
        guard let offset = response.body.u16(at: 4), let length = response.body.u16(at: 6),
              offset >= 64 else { return nil }
        return response.packet.slice(at: Int(offset), count: Int(length))
    }

    // MARK: Packet exchange

    struct Response {
        let status: UInt32
        let treeId: UInt32
        let sessionId: UInt64
        let packet: [UInt8]     // whole SMB2 message, header included
        var body: [UInt8] { Array(packet.dropFirst(64)) }
    }

    /// One request and its final response. Interim
    /// STATUS_PENDING answers and unsolicited oplock breaks are
    /// read past. A status other than success (or `allowing`)
    /// throws `AlohaSMBStatus`.
    private func request(command: UInt16, body: [UInt8],
                         expectedResponse: Int = 0,
                         allowing: Set<UInt32> = []) async throws -> Response {
        let packetLength = 64 + body.count
        // CreditCharge: reserved (0) in 2.0.2; in 2.1 it covers
        // the larger of request and expected response, in 64 KB
        // units, and the message id advances by it.
        let charge: UInt16 = dialect == 0x0210
            ? UInt16(max(1, (max(packetLength, expectedResponse) + 65_535) / 65_536)) : 0
        let id = messageId
        messageId += UInt64(max(1, charge))
        // Signing: only when the server requires it and the
        // session has a key (not guest/anonymous), over the whole
        // message with the signature field zeroed and the signed
        // flag set; the first 16 bytes of HMAC-SHA256 go in the
        // signature field.
        let signing = securityMode & 0x0002 != 0 && signingKey != nil && command != 0
        var writer = AlohaSMBWriter()
        writer.raw([0xFE, 0x53, 0x4D, 0x42])         // ProtocolId "\u{FE}SMB"
        writer.u16(64)                                // StructureSize
        writer.u16(charge)                            // CreditCharge
        writer.u32(0)                                 // Status / ChannelSequence
        writer.u16(command)
        writer.u16(64)                                // CreditRequest
        writer.u32(signing ? 0x0000_0008 : 0)         // Flags
        writer.u32(0)                                 // NextCommand
        writer.u64(id)                                // MessageId
        writer.u32(0x0000_FEFF)                       // ProcessId
        writer.u32(treeId)
        writer.u64(sessionId)
        writer.zeros(16)                              // Signature
        writer.raw(body)
        var packet = writer.bytes
        if signing, let key = signingKey {
            let signature = AlohaSMBHMAC.sha256(key: key, message: packet)
            packet.replaceSubrange(48..<64, with: signature.prefix(16))
        }
        // NetBIOS session header: a zero byte and the length,
        // big-endian, in three.
        var frame = AlohaSMBWriter()
        frame.u8(0)
        frame.u8(UInt8((packet.count >> 16) & 0xFF))
        frame.u8(UInt8((packet.count >> 8) & 0xFF))
        frame.u8(UInt8(packet.count & 0xFF))
        frame.raw(packet)
        try await send(frame.data)

        while true {
            let incoming = try await receivePacket()
            guard incoming.count >= 64, incoming[0] == 0xFE,
                  let status = incoming.u32(at: 8),
                  let responseCommand = incoming.u16(at: 12),
                  let responseId = incoming.u64(at: 24) else {
                throw AlohaSMBTransport()
            }
            // An oplock break is unsolicited (message id all ones);
            // a pending answer precedes the final one.
            if responseCommand == 18 && responseId == UInt64.max { continue }
            if status == AlohaSMBStatus.pending { continue }
            guard responseId == id, responseCommand == command else { throw AlohaSMBTransport() }
            let response = Response(status: status,
                                    treeId: incoming.u32(at: 36) ?? 0,
                                    sessionId: incoming.u64(at: 40) ?? 0,
                                    packet: incoming)
            guard status == AlohaSMBStatus.success || allowing.contains(status) else {
                throw AlohaSMBStatus(code: status)
            }
            return response
        }
    }

    private func send(_ data: Data) async throws {
        guard let socket else { throw AlohaSMBTransport() }
        let sent = AlohaSMBOneShot<Bool>()
        socket.send(content: data, completion: .contentProcessed { error in
            sent.resume(error == nil ? .success(true) : .failure(AlohaSMBTransport()))
        })
        try await sent.value()
    }

    private func receivePacket() async throws -> [UInt8] {
        let header = try await receiveExact(4)
        guard header[0] == 0 else { throw AlohaSMBTransport() }
        let length = Int(header[1]) << 16 | Int(header[2]) << 8 | Int(header[3])
        guard length >= 64, length <= 16 << 20 else { throw AlohaSMBTransport() }
        let packet = try await receiveExact(length)
        if packet.starts(with: [0xFF, 0x53, 0x4D, 0x42]) {
            // An SMB1 answer to an SMB2 negotiate: the SMB 1
            // client is asked first, so this is a server that
            // changed its mind; say so plainly.
            throw AlohaDriveError.message(
                "This server answered in SMB 1. Try again.")
        }
        return packet
    }

    private func receiveExact(_ count: Int) async throws -> [UInt8] {
        while received.count < count {
            guard let socket else { throw AlohaSMBTransport() }
            let chunk = AlohaSMBOneShot<Data>()
            socket.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { data, _, _, error in
                if let data, !data.isEmpty {
                    chunk.resume(.success(data))
                } else {
                    chunk.resume(.failure(AlohaSMBTransport()))
                }
                _ = error
            }
            received.append(try await chunk.value())
        }
        let out = [UInt8](received.prefix(count))
        received.removeFirst(count)
        return out
    }

    // MARK: CREATE / CLOSE

    /// Opens `inside` ("" is the share's top; backslashes on the
    /// wire) and returns its file id, end-of-file and attributes.
    private func create(_ inside: String, directory: Bool,
                        access: UInt32 = 0x0010_0081) async throws -> (fileId: [UInt8], size: UInt64, attributes: UInt32) {
        let name = AlohaSMBText.utf16(inside.replacingOccurrences(of: "/", with: "\\"))
        var writer = AlohaSMBWriter()
        writer.u16(57); writer.u8(0); writer.u8(0)    // StructureSize, SecurityFlags, OplockLevel
        writer.u32(2)                                 // ImpersonationLevel: impersonation
        writer.u64(0); writer.u64(0)                  // SmbCreateFlags, Reserved
        writer.u32(access)                            // DesiredAccess
        writer.u32(0)                                 // FileAttributes
        writer.u32(7)                                 // ShareAccess: read | write | delete
        writer.u32(1)                                 // CreateDisposition: OPEN
        writer.u32(directory ? 0x0000_0001 : 0x0000_0040)   // CreateOptions
        writer.u16(120); writer.u16(UInt16(name.count))
        writer.u32(0); writer.u32(0)                  // CreateContexts offset/length
        writer.raw(name)
        let response = try await request(command: 5, body: writer.bytes)
        guard let fileId = response.body.slice(at: 64, count: 16) else { throw AlohaSMBTransport() }
        return (fileId, response.body.u64(at: 48) ?? 0, response.body.u32(at: 56) ?? 0)
    }

    private func close(_ fileId: [UInt8]) async {
        var writer = AlohaSMBWriter()
        writer.u16(24); writer.u16(0); writer.u32(0)
        writer.raw(fileId)
        // A failed close is let go: the next call finds out, and
        // the retry replaces the connection (SMB.swift:290-293).
        _ = try? await request(command: 6, body: writer.bytes)
    }

    // MARK: Directory listing

    func list(_ inside: String) async throws -> [AlohaSMBEntry] {
        if let smb1 { return try await smb1.list(inside) }
        let (fileId, _, _) = try await create(inside, directory: true)
        var entries: [AlohaSMBEntry] = []
        do {
            var restart = true
            while true {
                let pattern = AlohaSMBText.utf16("*")
                var writer = AlohaSMBWriter()
                writer.u16(33)                        // StructureSize
                writer.u8(37)                         // FileIdBothDirectoryInformation
                writer.u8(restart ? 0x01 : 0)         // Flags: restart scans, then continue
                writer.u32(0)                         // FileIndex
                writer.raw(fileId)
                writer.u16(96); writer.u16(UInt16(pattern.count))
                writer.u32(65_536)                    // OutputBufferLength
                writer.raw(pattern)
                restart = false
                let response: Response
                do {
                    response = try await request(command: 14, body: writer.bytes,
                                                 expectedResponse: 65_600)
                } catch let status as AlohaSMBStatus where status.code == AlohaSMBStatus.noMoreFiles {
                    break
                }
                guard let offset = response.body.u16(at: 2),
                      let length = response.body.u32(at: 4), offset >= 64,
                      let buffer = response.packet.slice(at: Int(offset), count: Int(length)) else {
                    throw AlohaSMBTransport()
                }
                if buffer.isEmpty { break }
                entries += Self.directoryEntries(buffer)
            }
        } catch {
            await close(fileId)
            throw error
        }
        await close(fileId)
        return entries
    }

    /// FileIdBothDirectoryInformation entries (MS-FSCC): fixed
    /// part 104 bytes, the name last, NextEntryOffset chaining.
    private static func directoryEntries(_ buffer: [UInt8]) -> [AlohaSMBEntry] {
        var entries: [AlohaSMBEntry] = []
        var start = 0
        while start + 104 <= buffer.count {
            let nameLength = Int(buffer.u32(at: start + 60) ?? 0)
            guard let nameBytes = buffer.slice(at: start + 104, count: nameLength) else { break }
            let attributes = buffer.u32(at: start + 56) ?? 0
            entries.append(AlohaSMBEntry(
                name: AlohaSMBText.string(utf16: nameBytes[...]),
                isFolder: attributes & 0x0000_0010 != 0,
                isHidden: attributes & 0x0000_0002 != 0,
                isSystem: attributes & 0x0000_0004 != 0,
                size: buffer.u64(at: start + 40) ?? 0,
                modified: alohaSMBDate(buffer.u64(at: start + 24) ?? 0)))
            let next = Int(buffer.u32(at: start) ?? 0)
            if next == 0 { break }
            start += next
        }
        return entries
    }

    // MARK: Size and reads

    func size(_ inside: String) async throws -> UInt64 {
        if let smb1 { return try await smb1.size(inside) }
        let (fileId, createdSize, _) = try await create(inside, directory: false)
        // QUERY_INFO, FileStandardInformation: allocation size,
        // then end-of-file. The CREATE answer's size stands if a
        // server refuses the query.
        var writer = AlohaSMBWriter()
        writer.u16(41)                                // StructureSize
        writer.u8(1)                                  // InfoType: file
        writer.u8(5)                                  // FileStandardInformation
        writer.u32(4_096)                             // OutputBufferLength
        writer.u16(0); writer.u16(0)                  // InputBufferOffset, Reserved
        writer.u32(0)                                 // InputBufferLength
        writer.u32(0)                                 // AdditionalInformation
        writer.u32(0)                                 // Flags
        writer.raw(fileId)
        let response = try? await request(command: 16, body: writer.bytes)
        await close(fileId)
        guard let response,
              let offset = response.body.u16(at: 2),
              let length = response.body.u32(at: 4), offset >= 64, length >= 16,
              let buffer = response.packet.slice(at: Int(offset), count: Int(length)),
              let size = buffer.u64(at: 8) else {
            return createdSize
        }
        return size
    }

    /// Up to `length` bytes from `offset`; fewer at the file's
    /// end. Reads are chunked to the negotiated maximum (64 KB in
    /// 2.0.2, more in 2.1), the handle kept between reads.
    func read(_ inside: String, offset: UInt64, length: Int) async throws -> Data {
        if let smb1 { return try await smb1.read(inside, offset: offset, length: UInt32(clamping: length)) }
        do {
            return try await readOnce(inside, offset: offset, length: length)
        } catch let status as AlohaSMBStatus
            where status.code == AlohaSMBStatus.invalidHandle || status.code == AlohaSMBStatus.fileClosed {
            // The kept handle went stale; open it again once.
            readers.removeAll { $0.path == inside }
            return try await readOnce(inside, offset: offset, length: length)
        }
    }

    private func readOnce(_ inside: String, offset: UInt64, length: Int) async throws -> Data {
        let fileId: [UInt8]
        if let index = readers.firstIndex(where: { $0.path == inside }) {
            let kept = readers.remove(at: index)
            readers.append(kept)
            fileId = kept.fileId
        } else {
            fileId = try await create(inside, directory: false).fileId
            if readers.count >= 4 { await close(readers.removeFirst().fileId) }
            readers.append((inside, fileId))
        }
        var out = Data()
        var position = offset
        while out.count < length {
            let wanted = min(length - out.count, Int(maxReadSize), 1 << 20)
            var writer = AlohaSMBWriter()
            writer.u16(49); writer.u8(0); writer.u8(0)   // StructureSize, Padding, Flags
            writer.u32(UInt32(wanted))
            writer.u64(position)
            writer.raw(fileId)
            writer.u32(0)                                // MinimumCount
            writer.u32(0)                                // Channel
            writer.u32(0)                                // RemainingBytes
            writer.u16(0); writer.u16(0)                 // ReadChannelInfo offset/length
            let response: Response
            do {
                response = try await request(command: 8, body: writer.bytes,
                                             expectedResponse: wanted + 128)
            } catch let status as AlohaSMBStatus where status.code == AlohaSMBStatus.endOfFile {
                break
            }
            guard response.body.count > 2,
                  let dataLength = response.body.u32(at: 4),
                  let bytes = response.packet.slice(at: Int(response.body[2]),
                                                    count: Int(dataLength)) else {
                throw AlohaSMBTransport()
            }
            if bytes.isEmpty { break }
            out.append(contentsOf: bytes)
            position += UInt64(bytes.count)
            if bytes.count < wanted { break }            // short read: the file's end
        }
        return out
    }

    // MARK: Shares through srvsvc NetrShareEnum (MS-SRVS)
    //
    // DCE/RPC over the \srvsvc named pipe on IPC$: a bind, then
    // NetrShareEnum at level 1. Any failure here is reported as
    // "fill in the share name" by the caller-facing message,
    // except a refused account, which keeps its own words.

    func shares() async throws -> [(name: String, type: UInt32)] {
        if let smb1 { return try await smb1.shares() }
        do {
            return try await shareEnum()
        } catch let status as AlohaSMBStatus
            where status.code == AlohaSMBStatus.logonFailure
                || status.code == AlohaSMBStatus.accessDenied {
            throw status
        } catch let error as AlohaDriveError {
            throw error
        } catch {
            throw AlohaDriveError.message(
                "Aloha couldn't list this server's shares. Fill in the share name instead, as smb://\(host)/share.")
        }
    }

    private func shareEnum() async throws -> [(name: String, type: UInt32)] {
        let (fileId, _, _) = try await create("srvsvc", directory: false, access: 0xC000_0000)
        do {
            // Bind to the srvsvc interface (4b324fc8-1670-01d3-
            // 1278-5a47bf6ee188, version 3.0) with NDR transfer
            // syntax (8a885d04-1ceb-11c9-9fe8-08002b104860, 2.0).
            var bind = AlohaSMBWriter()
            bind.u8(5); bind.u8(0); bind.u8(11); bind.u8(0x03)   // version, minor, bind, first|last
            bind.raw([0x10, 0, 0, 0])                            // data representation: little-endian
            bind.u16(0); bind.u16(0); bind.u32(1)                 // frag length (patched), auth length, call id
            bind.u16(4_280); bind.u16(4_280); bind.u32(0)         // max xmit/recv frag, assoc group
            bind.u8(1); bind.zeros(3)                             // context items, reserved
            bind.u16(0); bind.u8(1); bind.u8(0)                   // context id, transfer syntaxes, reserved
            bind.raw([0xC8, 0x4F, 0x32, 0x4B, 0x70, 0x16, 0xD3, 0x01,
                      0x12, 0x78, 0x5A, 0x47, 0xBF, 0x6E, 0xE1, 0x88])
            bind.u16(3); bind.u16(0)
            bind.raw([0x04, 0x5D, 0x88, 0x8A, 0xEB, 0x1C, 0xC9, 0x11,
                      0x9F, 0xE8, 0x08, 0x00, 0x2B, 0x10, 0x48, 0x60])
            bind.u16(2); bind.u16(0)
            var bindBytes = bind.bytes
            bindBytes[8] = UInt8(bindBytes.count & 0xFF)
            bindBytes[9] = UInt8(bindBytes.count >> 8)
            let bindAck = try await pipeTransceive(fileId, bindBytes)
            guard bindAck.count >= 16, bindAck[2] == 12 else { throw AlohaSMBTransport() }

            // NetrShareEnum (opnum 15), level 1, no resume handle.
            var stub = AlohaSMBWriter()
            stub.u32(0x0002_0000)                                 // ServerName referent
            let serverName = AlohaSMBText.utf16("\\\\\(host)") + [0, 0]
            stub.u32(UInt32(serverName.count / 2)); stub.u32(0); stub.u32(UInt32(serverName.count / 2))
            stub.raw(serverName); stub.pad4()
            stub.u32(1); stub.u32(1)                              // Level, union discriminant
            stub.u32(0x0002_0004)                                 // ShareInfo container referent
            stub.u32(0); stub.u32(0)                              // EntriesRead, Buffer (null)
            stub.u32(0xFFFF_FFFF)                                 // PreferredMaximumLength
            stub.u32(0x0002_0008); stub.u32(0)                    // ResumeHandle referent and value
            var call = AlohaSMBWriter()
            call.u8(5); call.u8(0); call.u8(0); call.u8(0x03)     // version, minor, request, first|last
            call.raw([0x10, 0, 0, 0])
            call.u16(UInt16(24 + stub.count)); call.u16(0); call.u32(2)
            call.u32(UInt32(stub.count))                          // alloc hint
            call.u16(0); call.u16(15)                             // context id, opnum
            call.raw(stub.bytes)
            let reply = try await pipeTransceive(fileId, call.bytes)
            let shares = try Self.parseShareEnum(reply)
            await close(fileId)
            return shares
        } catch {
            await close(fileId)
            throw error
        }
    }

    /// One RPC PDU (or several fragments) over the pipe: IOCTL
    /// FSCTL_PIPE_TRANSCEIVE first, then READs until the last
    /// fragment is in. Returns the concatenated response stubs
    /// (for a bind, the whole ack PDU).
    private func pipeTransceive(_ fileId: [UInt8], _ pdu: [UInt8]) async throws -> [UInt8] {
        var writer = AlohaSMBWriter()
        writer.u16(57); writer.u16(0)                             // StructureSize, Reserved
        writer.u32(0x0011_C017)                                   // FSCTL_PIPE_TRANSCEIVE
        writer.raw(fileId)
        writer.u32(120); writer.u32(UInt32(pdu.count))            // InputOffset, InputCount
        writer.u32(0)                                             // MaxInputResponse
        writer.u32(0); writer.u32(0)                              // OutputOffset, OutputCount
        writer.u32(65_536)                                        // MaxOutputResponse
        writer.u32(1)                                             // Flags: FSCTL
        writer.u32(0)                                             // Reserved
        writer.raw(pdu)
        let response = try await request(command: 11, body: writer.bytes,
                                         expectedResponse: 65_600,
                                         allowing: [AlohaSMBStatus.bufferOverflow])
        guard let offset = response.body.u32(at: 32),
              let count = response.body.u32(at: 36),
              var collected = response.packet.slice(at: Int(offset), count: Int(count)) else {
            throw AlohaSMBTransport()
        }
        // More fragments may still be in the pipe.
        while !Self.rpcComplete(collected) {
            var read = AlohaSMBWriter()
            read.u16(49); read.u8(0); read.u8(0)
            read.u32(65_536); read.u64(0)
            read.raw(fileId)
            read.zeros(12); read.u16(0); read.u16(0)
            let more = try await request(command: 8, body: read.bytes,
                                         expectedResponse: 65_600,
                                         allowing: [AlohaSMBStatus.bufferOverflow])
            guard more.body.count > 2,
                  let dataLength = more.body.u32(at: 4),
                  let bytes = more.packet.slice(at: Int(more.body[2]),
                                                count: Int(dataLength)),
                  !bytes.isEmpty else {
                throw AlohaSMBTransport()
            }
            collected += bytes
            if collected.count > 4 << 20 { throw AlohaSMBTransport() }
        }
        // A bind ack is returned whole; a response's stubs are
        // joined across fragments (24-byte response header each).
        if collected.count >= 3, collected[2] == 12 { return collected }
        var stub: [UInt8] = []
        var start = 0
        while start + 24 <= collected.count {
            guard collected[start + 2] == 2,
                  let fragLength = collected.u16(at: start + 8),
                  start + Int(fragLength) <= collected.count else {
                throw AlohaSMBTransport()
            }
            stub += collected[(start + 24)..<(start + Int(fragLength))]
            start += Int(fragLength)
        }
        guard !stub.isEmpty else { throw AlohaSMBTransport() }
        return stub
    }

    /// Whether `collected` holds whole RPC PDUs ending in a
    /// last-fragment one.
    private static func rpcComplete(_ collected: [UInt8]) -> Bool {
        var start = 0
        var last = false
        while start + 16 <= collected.count {
            guard let fragLength = collected.u16(at: start + 8), fragLength >= 16,
                  start + Int(fragLength) <= collected.count else { return false }
            last = collected[start + 3] & 0x02 != 0
            start += Int(fragLength)
        }
        return start == collected.count && last && start > 0
    }

    /// The NetrShareEnum level-1 reply stub: the info struct,
    /// its container and array, then the names and remarks.
    private static func parseShareEnum(_ stub: [UInt8]) throws -> [(name: String, type: UInt32)] {
        var reader = AlohaSMBNDRReader(bytes: stub)
        guard let level = reader.u32(), level == 1,
              reader.u32() == 1,                       // union discriminant
              reader.u32() != 0,                       // container referent
              let entriesRead = reader.u32() else {
            throw AlohaSMBTransport()
        }
        if entriesRead == 0 { return [] }
        guard reader.u32() != 0,                       // buffer referent
              let maxCount = reader.u32() else {
            throw AlohaSMBTransport()
        }
        let count = Int(min(entriesRead, maxCount))
        guard count <= 4_096 else { throw AlohaSMBTransport() }
        var fixed: [(nameReferent: UInt32, type: UInt32, remarkReferent: UInt32)] = []
        for _ in 0..<count {
            guard let name = reader.u32(), let type = reader.u32(),
                  let remark = reader.u32() else { throw AlohaSMBTransport() }
            fixed.append((name, type, remark))
        }
        var shares: [(name: String, type: UInt32)] = []
        for entry in fixed {
            let name = entry.nameReferent != 0 ? try reader.string() : ""
            if entry.remarkReferent != 0 { _ = try reader.string() }
            shares.append((name, entry.type))
        }
        return shares
    }
}

/// Sequential NDR reading for the share-enum reply.
struct AlohaSMBNDRReader {
    let bytes: [UInt8]
    var index = 0
    mutating func u32() -> UInt32? {
        defer { index += 4 }
        return bytes.u32(at: index)
    }
    /// A conformant varying string: max count, offset, actual
    /// count, UTF-16 characters, padding to four bytes.
    mutating func string() throws -> String {
        guard u32() != nil, u32() != nil, let actual = u32(),
              actual <= 65_536,
              let chars = bytes.slice(at: index, count: Int(actual) * 2) else {
            throw AlohaSMBTransport()
        }
        index += Int(actual) * 2
        while index % 4 != 0 { index += 1 }
        return AlohaSMBText.string(utf16: chars[...])
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
    }
}

// MARK: - Small async helpers

/// A counting semaphore for async callers (Yingxia's connection
/// turn, SMB.swift:232).
final class AlohaSMBSemaphore: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(value: Int) { self.value = value }

    func wait() async {
        await withCheckedContinuation { continuation in
            let ready = lock.withLock { () -> Bool in
                if value > 0 { value -= 1; return true }
                waiters.append(continuation)
                return false
            }
            if ready { continuation.resume() }
        }
    }

    func signal() async {
        let next = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            if waiters.isEmpty { value += 1; return nil }
            return waiters.removeFirst()
        }
        next?.resume()
    }
}

/// A continuation resumed once, whichever side arrives first.
final class AlohaSMBOneShot<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<T, Error>?
    private var continuation: CheckedContinuation<T, Error>?

    func resume(_ outcome: Result<T, Error>) {
        let waiting = lock.withLock { () -> CheckedContinuation<T, Error>? in
            guard result == nil else { return nil }
            result = outcome
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: outcome)
    }

    func value() async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let ready = lock.withLock { () -> Result<T, Error>? in
                if let result { return result }
                self.continuation = continuation
                return nil
            }
            if let ready { continuation.resume(with: ready) }
        }
    }
}

// MARK: - Loopback relay (Yingxia `SMBRelay`, SMB.swift:330-427)
//
// Serves SMB files to the player over loopback, behind a
// per-launch token, with ranges. iOS takes a suspended app's
// listening sockets; the next link asks for the file's address
// again, which listens anew.

actor AlohaSMBRelay {
    static let shared = AlohaSMBRelay()
    private let token = UUID().uuidString.lowercased()
    private let queue = DispatchQueue(label: "aloha.smb.relay")
    private var listener: NWListener?
    private var base: URL?
    private var starting: Task<URL, Error>?
    /// The files served, by number; one number per server and path.
    private var files: [Int: (server: AlohaAListServer, path: String, length: Int64)] = [:]
    private var numbers: [String: Int] = [:]

    func address(server: AlohaAListServer, path: String, length: Int64, name: String) async throws -> URL {
        let key = server.id + "\n" + server.address + "\n" + path
        let number = numbers[key] ?? (files.count + 1)
        numbers[key] = number; files[number] = (server, path, length)
        let base = try await start()
        // The name goes last, for its extension.
        return base.appending(path: "\(number)").appending(path: name.isEmpty ? "file" : name)
    }

    private func file(_ number: Int) -> (server: AlohaAListServer, path: String, length: Int64)? { files[number] }

    private func start() async throws -> URL {
        if let base, listener?.state == .ready { return base }
        if let starting { return try await starting.value }
        listener?.cancel(); listener = nil; base = nil
        let task = Task { try await self.listen() }
        starting = task
        defer { starting = nil }
        let address = try await task.value
        base = address
        return address
    }

    private func listen() async throws -> URL {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server: NWListener
        do {
            server = try NWListener(using: parameters)
        } catch {
            throw AlohaDriveError.message("Aloha couldn't open a local port to play this file.")
        }
        listener = server
        let token = token
        server.newConnectionHandler = { connection in
            connection.start(queue: .global(qos: .userInitiated))
            Self.receive(connection, buffer: Data(), token: token)
        }
        let ready = AlohaSMBOneShot<URL>()
        server.stateUpdateHandler = { state in
            switch state {
            case .ready:
                guard let port = server.port else { return }
                ready.resume(.success(URL(string: "http://127.0.0.1:\(port.rawValue)/\(token)/")!))
            case .failed(let error): ready.resume(.failure(error))
            case .cancelled: ready.resume(.failure(CancellationError()))
            default: break
            }
        }
        server.start(queue: queue)
        return try await ready.value()
    }

    private nonisolated static func receive(_ connection: NWConnection, buffer: Data, token: String) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, complete, error in
            var bytes = buffer
            if let data { bytes.append(data) }
            if bytes.range(of: Data("\r\n\r\n".utf8)) != nil {
                Task { await serve(connection, request: bytes, token: token) }
            } else if error != nil || complete || bytes.count > 16_384 {
                connection.cancel()
            } else {
                receive(connection, buffer: bytes, token: token)
            }
        }
    }

    private static func serve(_ connection: NWConnection, request: Data, token: String) async {
        defer { connection.cancel() }
        let lines = String(decoding: request, as: UTF8.self).components(separatedBy: "\r\n")
        let fields = (lines.first ?? "").split(separator: " ")
        guard fields.count >= 2, fields[0] == "GET" || fields[0] == "HEAD" else {
            _ = await send(connection, status: 405); return
        }
        let parts = fields[1].split(separator: "?")[0].split(separator: "/")
        guard parts.count >= 2, parts[0] == token, let number = Int(parts[1]),
              let file = await shared.file(number) else {
            _ = await send(connection, status: 404); return
        }
        let header = lines.first { $0.lowercased().hasPrefix("range: bytes=") }?.lowercased()
        let size = file.length
        guard let (range, status) = span(header, size: size) else {
            _ = await send(connection, status: 416, extra: "Content-Range: bytes */\(size)\r\n"); return
        }
        let extra = status == 206 ? "Content-Range: bytes \(range.lowerBound)-\(range.upperBound)/\(size)\r\n" : ""
        guard await send(connection, status: status, length: size == 0 ? 0 : range.count, extra: extra),
              fields[0] == "GET", size > 0 else { return }
        var position = range.lowerBound
        while position <= range.upperBound {
            // 1 MB at a time: a player that jumps elsewhere closes
            // the connection, and the next write says so.
            let count = Int(min(range.upperBound - position + 1, 1 << 20))
            guard let data = try? await AlohaSMB.shared.read(file.server, path: file.path,
                                                             offset: position, length: count),
                  !data.isEmpty, await write(connection, data) else { return }
            position += Int64(data.count)
        }
    }

    /// The span a Range header asks for (Yingxia
    /// `LocalMediaServer.span`, LocalMediaServer.swift:132-140).
    private nonisolated static func span(_ header: String?, size: Int64) -> (range: ClosedRange<Int64>, status: Int)? {
        guard let header, size > 0 else { return (0...max(0, size - 1), 200) }
        let spec = header.dropFirst("range: bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
        guard spec.count == 2 else { return (0...size - 1, 200) }
        let low: Int64? = Int64(spec[0])
        let high: Int64? = Int64(spec[1])
        let start: Int64 = low ?? max(0, size - (high ?? 0))
        let end: Int64 = low == nil ? size - 1 : min(high ?? size - 1, size - 1)
        guard start <= end, start < size else { return nil }
        return (start...end, 206)
    }

    private static func send(_ connection: NWConnection, status: Int, length: Int = 0, extra: String = "") async -> Bool {
        let reasons: [Int: String] = [200: "OK", 206: "Partial Content", 404: "Not Found",
                                      405: "Method Not Allowed", 416: "Range Not Satisfiable"]
        let reason: String = reasons[status] ?? "Error"
        let header = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/octet-stream\r\nContent-Length: \(length)\r\nAccept-Ranges: bytes\r\n\(extra)Connection: close\r\n\r\n"
        return await write(connection, Data(header.utf8))
    }

    private static func write(_ connection: NWConnection, _ data: Data) async -> Bool {
        await withCheckedContinuation { continuation in
            connection.send(content: data, completion: .contentProcessed { error in
                continuation.resume(returning: error == nil)
            })
        }
    }
}

// MARK: - SMB 1 client (SMB1.swift:1-671, ported)

/// A status an SMB 1 server answered with, in NT form (old DOS-style codes are translated).
struct AlohaSMB1Status: Error, Equatable {
    let code: UInt32
    /// An answer that doesn't read as SMB 1.
    static let malformed = AlohaSMB1Status(code: 0xC000_0001)
}

/// SMB 1 ("NT LM 0.12", also called CIFS), for servers that speak nothing newer: router and older NAS firmware,
/// Windows XP, Samba set to `server max protocol = NT1`. This asks first: its NEGOTIATE offers SMB 1 and SMB 2, as
/// Windows' does, and a server that answers in SMB 2 is left to the SMB 2 client above. It does what Cloud Files
/// needs: NTLMv2 sign-in (signed where the server requires it), the list of shares (srvsvc NetrShareEnum through
/// the IPC$ pipe), folder listings (TRANS2 FIND_FIRST2/FIND_NEXT2) and reads (READ_ANDX). Calls take turns
/// (`AlohaSMBConnection`), so one request is out at a time. (SMB1.swift:12-18; the extended-security sign-in uses
/// this file's own NTLMSSP (`AlohaSMBNTLM`, no key exchange offered, so no RC4) where Yingxia used
/// Vendor/SMBClient's NTLM — a stated adaptation)
final class AlohaSMB1Client: @unchecked Sendable {
    private let host: String
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "aloha.smb1", qos: .userInitiated)
    private var mid: UInt16 = 0
    private var uid: UInt16 = 0
    private var tid: UInt16 = 0
    /// Unicode, NT status codes, long names, extended security (cleared for a server without it).
    private var flags2: UInt16 = 0xC841
    private var maxBuffer = 4356
    private var sessionKey: UInt32 = 0
    private var signingKey: Data?
    private var sequence: UInt32 = 0
    /// Bytes per READ_ANDX: up to 1 MB where the server takes large reads, else what fits in its buffer.
    private var readSize = 61440
    /// Files open for reading, newest last: a video's reads keep its handle instead of opening it per read.
    private var files: [(path: String, fid: UInt16, size: UInt64)] = []

    init(host: String, port: Int) {
        self.host = host
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 445, using: .tcp)
    }

    func login(user: String?, password: String?, domain: String?, share: String?) async throws -> Bool {
        try await connect()
        guard let server = await negotiate() else {
            disconnect()
            return false
        }
        try await sessionSetup(server, user: user ?? "", password: password ?? "", domain: domain)
        try await treeConnect(share ?? "IPC$")
        return true
    }

    func disconnect() { connection.cancel() }

    // MARK: Sign-in

    private struct Server {
        let securityMode: UInt8
        let challenge: Data
        let domain: String
    }

    /// The server's terms, or nil when it answered in SMB 2, didn't take SMB 1, or didn't answer in 5 s.
    private func negotiate() async -> Server? {
        var dialects = Data()
        for dialect in ["NT LM 0.12", "SMB 2.002", "SMB 2.???"] {
            dialects.append(2)
            dialects.append(contentsOf: Data(dialect.utf8))
            dialects.append(0)
        }
        let timer = Task { [self] in
            try await Task.sleep(for: .seconds(5))
            connection.cancel()
        }
        defer { timer.cancel() }
        guard let mid = try? await send(Command.negotiate, words: Data(), bytes: dialects),
              let reply = try? await reply(mid), reply.words.count == 34, smb1u16(reply.words, 0) == 0 else { return nil }
        let words = reply.words
        let capabilities = smb1u32(words, 19)
        // NT_SMBS: the server takes NT_CREATE_ANDX and TRANS2, which everything here uses.
        guard capabilities & 0x10 != 0 else { return nil }
        maxBuffer = Int(smb1u32(words, 7))
        sessionKey = smb1u32(words, 15)
        if capabilities & 0x8000_0000 == 0 { flags2 &= ~0x0800 }
        readSize = capabilities & 0x4000 != 0 ? 1 << 20 : max(1024, min(maxBuffer - 64, 61440))
        // Without extended security: the challenge, then the server's domain (workgroup).
        let length = Int(words[words.startIndex + 33])
        let bytes = reply.bytes
        let challenge = capabilities & 0x8000_0000 == 0 && bytes.count >= length ? Data(bytes.prefix(length)) : Data()
        let domain = challenge.isEmpty ? "" : smb1string(Data(bytes.dropFirst(length)), unicode: smb1u16(reply.raw, 10) & 0x8000 != 0)
        return Server(securityMode: words[words.startIndex + 2], challenge: challenge, domain: domain)
    }

    private func sessionSetup(_ server: Server, user: String, password: String, domain: String?) async throws {
        let signing = server.securityMode & 0x08 != 0
        if signing { flags2 |= 0x0004 }
        // Unicode, large files, NT SMBs, NT status codes, large reads, and extended security when the server has it.
        let extended = flags2 & 0x0800 != 0
        let capabilities: UInt32 = 0x4 | 0x8 | 0x10 | 0x40 | 0x4000 | (extended ? 0x8000_0000 : 0)
        var words = AlohaSMB1Writer()
        words.u8(0xFF); words.u8(0); words.u16(0)
        words.u16(61440); words.u16(1); words.u16(1); words.u32(sessionKey)
        guard extended else {
            // NTLMv2 against the negotiated challenge; with no account (or share-level security), no response: a guest.
            let account = !user.isEmpty && server.securityMode & 0x01 != 0 && server.challenge.count == 8
            let key = Self.ntowfv2(user: user, password: password, domain: domain ?? server.domain)
            let client = AlohaSMB1Crypto.randomBytes(count: 8)
            let blob = Self.ntlmv2Blob(targetInfo: Data(count: 4))
            let proof = AlohaSMB1Crypto.hmacMD5(key: key, data: server.challenge + blob)
            let lm = account ? AlohaSMB1Crypto.hmacMD5(key: key, data: server.challenge + client) + client : Data()
            let nt = account ? proof + blob : Data()
            words.u16(UInt16(lm.count)); words.u16(UInt16(nt.count)); words.u32(0); words.u32(capabilities)
            var bytes = lm + nt
            if (32 + 1 + words.data.count + 2 + bytes.count) % 2 == 1 { bytes.append(0) }
            bytes += smb1utf16z(account ? user : "") + smb1utf16z(account ? domain ?? server.domain : "") + smb1utf16z("") + smb1utf16z("")
            let reply = try await call(Command.sessionSetup, words: words.data, bytes: bytes)
            uid = reply.uid
            // [MS-CIFS] 3.2.5.3: the signing key is the session key and the NT response.
            if signing, account, smb1u16(reply.words, 4) & 1 == 0 { startSigning(AlohaSMB1Crypto.hmacMD5(key: key, data: proof) + nt) }
            return
        }
        // NTLMSSP, as the SMB 2 client above signs in.
        let negotiate = Data(AlohaSMBNTLM.negotiateMessage())
        let first = try await call(Command.sessionSetup, words: setupWords(words, blob: negotiate, capabilities: capabilities),
                                   bytes: setupBytes(negotiate), allowing: [Status.moreProcessing])
        uid = first.uid
        let blob = Data(first.bytes.prefix(Int(smb1u16(first.words, 6))))
        guard let token = AlohaSMBSPNEGO.ntlmToken(in: [UInt8](blob)),
              let challenge = AlohaSMBNTLM.parseChallenge(token) else { throw AlohaSMB1Status.malformed }
        let (message, sessionKey) = AlohaSMBNTLM.authenticateMessage(
            user: user, domain: domain ?? "", password: password, challenge: challenge)
        let authenticate = Data(message)
        let second = try await call(Command.sessionSetup, words: setupWords(words, blob: authenticate, capabilities: capabilities), bytes: setupBytes(authenticate))
        uid = second.uid
        if signing, !user.isEmpty, let sessionKey, smb1u16(second.words, 4) & 1 == 0 {
            startSigning(Data(sessionKey))
        }
    }

    private func setupWords(_ words: AlohaSMB1Writer, blob: Data, capabilities: UInt32) -> Data {
        var words = words
        words.u16(UInt16(blob.count)); words.u32(0); words.u32(capabilities)
        return words.data
    }

    /// The security blob, then empty native OS and LAN manager names, aligned for Unicode.
    private func setupBytes(_ blob: Data) -> Data {
        var bytes = blob
        if (32 + 1 + 24 + 2 + bytes.count) % 2 == 1 { bytes.append(0) }
        return bytes + smb1utf16z("") + smb1utf16z("")
    }

    /// Signing from the next request on; the session setup's answer took sequence number 1.
    private func startSigning(_ key: Data) {
        signingKey = key
        sequence = 2
        readSize = min(readSize, 61440)
    }

    private func treeConnect(_ share: String) async throws {
        var words = AlohaSMB1Writer()
        words.u8(0xFF); words.u8(0); words.u16(0); words.u16(0); words.u16(1)
        // An empty password (the session's account is what counts), then the path, aligned at byte 44.
        let bytes = Data([0]) + smb1utf16z("\\\\" + host + "\\" + share) + Data("?????".utf8) + [0]
        tid = try await call(Command.treeConnect, words: words.data, bytes: bytes).tid
    }

    static func ntowfv2(user: String, password: String, domain: String) -> Data {
        AlohaSMB1Crypto.hmacMD5(key: AlohaSMB1Crypto.md4(smb1utf16(password)), data: smb1utf16(user.uppercased() + domain))
    }

    /// NTLMv2's client blob: the time, a client challenge and the server's target information.
    static func ntlmv2Blob(targetInfo: Data) -> Data {
        var blob = AlohaSMB1Writer()
        blob.u8(1); blob.u8(1); blob.u16(0); blob.u32(0)
        blob.u64(UInt64((Date().timeIntervalSince1970 + 11_644_473_600) * 10_000_000))
        blob.append(AlohaSMB1Crypto.randomBytes(count: 8)); blob.u32(0); blob.append(targetInfo); blob.u32(0)
        return blob.data
    }

    // MARK: Shares, folders and files

    func shares() async throws -> [(name: String, type: UInt32)] {
        let fid = try await open("\\srvsvc", access: 0x0012_019F, shareAccess: 0x3, options: 0).fid
        let ack = try await transactPipe(fid, Self.rpcBind())
        guard ack.count > 2, ack[ack.startIndex + 2] == 12 else { throw AlohaSMB1Status(code: 0xC000_0022) }
        let stub = try await rpcStub(transactPipe(fid, Self.rpcRequest(Self.shareEnumStub(host: host))), fid: fid)
        try? await close(fid)
        return try Self.shareList(stub)
    }

    func list(_ path: String) async throws -> [AlohaSMBEntry] {
        let folder = path.isEmpty ? "" : path.replacingOccurrences(of: "/", with: "\\") + "\\"
        var parameters = AlohaSMB1Writer()
        // Hidden, system and folder entries too; up to 512 at a time; closed at the end; SMB_FIND_FILE_BOTH_DIRECTORY_INFO.
        parameters.u16(0x16); parameters.u16(512); parameters.u16(0x2); parameters.u16(0x104); parameters.u32(0)
        var reply: (parameters: Data, data: Data)
        do {
            reply = try await trans2(0x1, parameters: parameters.data + smb1utf16z("\\" + folder + "*"))
        } catch let status as AlohaSMB1Status where status.code == Status.noSuchFile {
            return []
        }
        let search = smb1u16(reply.parameters, 0)
        var entries = Self.entries(reply.data, count: Int(smb1u16(reply.parameters, 2)))
        var end = smb1u16(reply.parameters, 4) != 0 || entries.isEmpty
        var rounds = 0
        while !end, let last = entries.last, rounds < 1000 {
            rounds += 1
            var next = AlohaSMB1Writer()
            // Continue from the last entry; closed at the end.
            next.u16(search); next.u16(512); next.u16(0x104); next.u32(0); next.u16(0xA)
            reply = try await trans2(0x2, parameters: next.data + smb1utf16z(last.name))
            let more = Self.entries(reply.data, count: Int(smb1u16(reply.parameters, 0)))
            entries += more
            end = smb1u16(reply.parameters, 2) != 0 || more.isEmpty
        }
        return entries
    }

    func size(_ path: String) async throws -> UInt64 { try await file(path).size }

    func read(_ path: String, offset: UInt64, length: UInt32) async throws -> Data {
        let fid = try await file(path).fid
        var data = Data()
        while data.count < Int(length) {
            let count = min(Int(length) - data.count, readSize)
            let piece: Data
            do {
                piece = try await readAndX(fid, offset: offset + UInt64(data.count), count: count)
            } catch let status as AlohaSMB1Status where status.code == Status.endOfFile {
                break
            } catch is AlohaSMB1Status where count > 61440 {
                // A server that refuses large reads after all: 60 KB at a time.
                readSize = 61440
                continue
            }
            if piece.isEmpty { break }
            data += piece
        }
        return data
    }

    private func file(_ path: String) async throws -> (fid: UInt16, size: UInt64) {
        if let index = files.firstIndex(where: { $0.path == path }) {
            let file = files.remove(at: index)
            files.append(file)
            return (file.fid, file.size)
        }
        // Read access, shared with other readers and writers; not a folder.
        let file = try await open("\\" + path.replacingOccurrences(of: "/", with: "\\"), access: 0x0012_0089, shareAccess: 0x7, options: 0x40)
        if files.count >= 4 { try? await close(files.removeFirst().fid) }
        files.append((path, file.fid, file.size))
        return file
    }

    /// NT_CREATE_ANDX: the open file's number and its size.
    private func open(_ path: String, access: UInt32, shareAccess: UInt32, options: UInt32) async throws -> (fid: UInt16, size: UInt64) {
        let name = smb1utf16(path)
        var words = AlohaSMB1Writer()
        words.u8(0xFF); words.u8(0); words.u16(0); words.u8(0)
        words.u16(UInt16(clamping: name.count)); words.u32(0); words.u32(0); words.u32(access); words.u64(0); words.u32(0)
        // FILE_OPEN, impersonation level 2, no security flags.
        words.u32(shareAccess); words.u32(1); words.u32(options); words.u32(2); words.u8(0)
        // The name starts at byte 84: one byte of padding after the byte count.
        let reply = try await call(Command.ntCreate, words: words.data, bytes: Data([0]) + name + [0, 0])
        return (smb1u16(reply.words, 5), smb1u64(reply.words, 55))
    }

    private func close(_ fid: UInt16) async throws {
        var words = AlohaSMB1Writer()
        words.u16(fid); words.u32(0xFFFF_FFFF)
        _ = try await call(Command.close, words: words.data, bytes: Data())
    }

    private func readAndX(_ fid: UInt16, offset: UInt64, count: Int) async throws -> Data {
        var words = AlohaSMB1Writer()
        words.u8(0xFF); words.u8(0); words.u16(0); words.u16(fid); words.u32(UInt32(truncatingIfNeeded: offset))
        words.u16(UInt16(truncatingIfNeeded: count)); words.u16(UInt16(truncatingIfNeeded: count))
        words.u32(UInt32(count >> 16)); words.u16(0); words.u32(UInt32(truncatingIfNeeded: offset >> 32))
        let reply = try await call(Command.readAndX, words: words.data, bytes: Data(), allowing: [Status.bufferOverflow])
        let start = Int(smb1u16(reply.words, 12)), length = Int(smb1u16(reply.words, 10)) | Int(smb1u16(reply.words, 14)) << 16
        guard start > 0, start < reply.raw.count else { return Data() }
        return Data(reply.raw[(reply.raw.startIndex + start)..<(reply.raw.startIndex + min(reply.raw.count, start + length))])
    }

    // MARK: Transactions

    private func trans2(_ subcommand: UInt16, parameters: Data) async throws -> (parameters: Data, data: Data) {
        // Bytes start at 65: a pad and an empty Unicode name, then the parameters at 68.
        var words = AlohaSMB1Writer()
        words.u16(UInt16(parameters.count)); words.u16(0); words.u16(64); words.u16(61440)
        words.u8(0); words.u8(0); words.u16(0); words.u32(0); words.u16(0)
        words.u16(UInt16(parameters.count)); words.u16(68); words.u16(0); words.u16(UInt16(68 + parameters.count))
        words.u8(1); words.u8(0); words.u16(subcommand)
        let mid = try await send(Command.trans2, words: words.data, bytes: Data(count: 3) + parameters)
        return try await transactionReply(mid)
    }

    /// TRANSACT_NMPIPE: writes a request to the pipe and reads the start of its answer.
    private func transactPipe(_ fid: UInt16, _ request: Data) async throws -> Data {
        // Bytes start at 67: a pad, the name \PIPE\, two more pads, then the data at 84.
        var words = AlohaSMB1Writer()
        words.u16(0); words.u16(UInt16(request.count)); words.u16(0); words.u16(61440)
        words.u8(0); words.u8(0); words.u16(0); words.u32(0); words.u16(0)
        words.u16(0); words.u16(84); words.u16(UInt16(request.count)); words.u16(84)
        words.u8(2); words.u8(0); words.u16(0x26); words.u16(fid)
        let mid = try await send(Command.transaction, words: words.data, bytes: Data(count: 1) + smb1utf16z("\\PIPE\\") + Data(count: 2) + request)
        return try await transactionReply(mid).data
    }

    /// A transaction's parameters and data, gathered from as many answers as the server split them into.
    private func transactionReply(_ mid: UInt16) async throws -> (parameters: Data, data: Data) {
        var parameters = Data(), data = Data()
        var received = (parameters: 0, data: 0)
        while true {
            let reply = try await reply(mid, allowing: [Status.bufferOverflow])
            let words = reply.words
            guard words.count >= 20 else { break }
            let count = (parameters: Int(smb1u16(words, 6)), data: Int(smb1u16(words, 12)))
            place(&parameters, from: reply.raw, at: Int(smb1u16(words, 8)), count: count.parameters, displacement: Int(smb1u16(words, 10)))
            place(&data, from: reply.raw, at: Int(smb1u16(words, 14)), count: count.data, displacement: Int(smb1u16(words, 16)))
            received = (received.parameters + count.parameters, received.data + count.data)
            if count == (0, 0) || (received.parameters >= Int(smb1u16(words, 0)) && received.data >= Int(smb1u16(words, 2))) { break }
        }
        return (parameters, data)
    }

    private func place(_ buffer: inout Data, from raw: Data, at offset: Int, count: Int, displacement: Int) {
        guard count > 0, offset >= 0, offset + count <= raw.count else { return }
        if buffer.count < displacement + count { buffer += Data(count: displacement + count - buffer.count) }
        let start = raw.startIndex + offset
        buffer.replaceSubrange(displacement..<(displacement + count), with: raw[start..<(start + count)])
    }

    // MARK: srvsvc

    /// A response's stub, from its fragments: what the transaction returned, then reads from the pipe for the rest.
    private func rpcStub(_ first: Data, fid: UInt16) async throws -> Data {
        var buffer = first, stub = Data(), offset = 0
        for _ in 0..<256 {
            while buffer.count < offset + 24 || buffer.count < offset + Int(smb1u16(buffer, offset + 8)) {
                let more = try await readAndX(fid, offset: 0, count: 61440)
                guard !more.isEmpty else { throw AlohaSMB1Status.malformed }
                buffer += more
            }
            let length = Int(smb1u16(buffer, offset + 8))
            guard buffer[buffer.startIndex + offset + 2] == 2, length >= 24 else { throw AlohaSMB1Status(code: 0xC000_0022) }
            stub += buffer[(buffer.startIndex + offset + 24)..<(buffer.startIndex + offset + length)]
            if buffer[buffer.startIndex + offset + 3] & 0x02 != 0 { return stub }
            offset += length
        }
        throw AlohaSMB1Status.malformed
    }

    static func rpcBind() -> Data {
        var bind = AlohaSMB1Writer()
        // Version 5.0, bind, first and last fragment, little-endian, 72 bytes, call 1; 4280-byte fragments.
        bind.u8(5); bind.u8(0); bind.u8(11); bind.u8(3); bind.u32(0x10); bind.u16(72); bind.u16(0); bind.u32(1)
        bind.u16(4280); bind.u16(4280); bind.u32(0)
        // One context: srvsvc 3.0 over NDR 2.0.
        bind.u8(1); bind.u8(0); bind.u16(0); bind.u16(0); bind.u8(1); bind.u8(0)
        bind.append(Data([0xC8, 0x4F, 0x32, 0x4B, 0x70, 0x16, 0xD3, 0x01, 0x12, 0x78, 0x5A, 0x47, 0xBF, 0x6E, 0xE1, 0x88])); bind.u16(3); bind.u16(0)
        bind.append(Data([0x04, 0x5D, 0x88, 0x8A, 0xEB, 0x1C, 0xC9, 0x11, 0x9F, 0xE8, 0x08, 0x00, 0x2B, 0x10, 0x48, 0x60])); bind.u32(2)
        return bind.data
    }

    /// NetrShareEnum (opnum 15) as a request, call 2.
    static func rpcRequest(_ stub: Data) -> Data {
        var request = AlohaSMB1Writer()
        request.u8(5); request.u8(0); request.u8(0); request.u8(3); request.u32(0x10)
        request.u16(UInt16(24 + stub.count)); request.u16(0); request.u32(2)
        request.u32(UInt32(stub.count)); request.u16(0); request.u16(15)
        request.append(stub)
        return request.data
    }

    /// NetrShareEnum's arguments: the server's name, level 1 with an empty container, no length limit, resume at 0.
    static func shareEnumStub(host: String) -> Data {
        let name = smb1utf16z("\\\\" + host), count = UInt32(name.count / 2)
        var stub = AlohaSMB1Writer()
        stub.u32(0x2_0000); stub.u32(count); stub.u32(0); stub.u32(count); stub.append(name); stub.align(4)
        stub.u32(1); stub.u32(1); stub.u32(0x2_0004); stub.u32(0); stub.u32(0)
        stub.u32(0xFFFF_FFFF)
        stub.u32(0x2_0008); stub.u32(0)
        return stub.data
    }

    /// The names and types in NetrShareEnum's answer (SHARE_INFO_1).
    static func shareList(_ stub: Data) throws -> [(name: String, type: UInt32)] {
        var reader = AlohaSMB1NDRReader(data: stub)
        // The answer's own status, last: access denied, say.
        if stub.count >= 4, smb1u32(stub, stub.count - 4) != 0 { throw AlohaSMB1Status(code: 0xC000_0022) }
        _ = reader.u32(); _ = reader.u32()
        guard reader.u32() != 0 else { return [] }
        let count = Int(reader.u32())
        guard reader.u32() != 0, count > 0, count < 100_000 else { return [] }
        _ = reader.u32()
        let items = (0..<count).map { _ in (name: reader.u32(), type: reader.u32(), remark: reader.u32()) }
        return items.map { item in
            let name = item.name != 0 ? reader.string() : ""
            if item.remark != 0 { _ = reader.string() }
            return (name, item.type)
        }
    }

    /// SMB_FIND_FILE_BOTH_DIRECTORY_INFO entries.
    static func entries(_ data: Data, count: Int) -> [AlohaSMBEntry] {
        var entries: [AlohaSMBEntry] = [], offset = 0
        for _ in 0..<max(0, count) {
            let length = Int(smb1u32(data, offset + 60))
            guard offset + 94 + length <= data.count else { break }
            let start = data.startIndex + offset + 94
            let attributes = smb1u32(data, offset + 56), written = smb1u64(data, offset + 24)
            entries.append(AlohaSMBEntry(name: smb1string(Data(data[start..<(start + length)]), unicode: true),
                                    isFolder: attributes & 0x10 != 0, isHidden: attributes & 0x2 != 0, isSystem: attributes & 0x4 != 0,
                                    size: smb1u64(data, offset + 40),
                                    modified: written == 0 ? nil : Date(timeIntervalSince1970: Double(written) / 10_000_000 - 11_644_473_600)))
            let next = Int(smb1u32(data, offset))
            guard next > 0 else { break }
            offset += next
        }
        return entries
    }

    // MARK: Messages

    private enum Command {
        static let close: UInt8 = 0x04, transaction: UInt8 = 0x25, readAndX: UInt8 = 0x2E, trans2: UInt8 = 0x32
        static let negotiate: UInt8 = 0x72, sessionSetup: UInt8 = 0x73, treeConnect: UInt8 = 0x75, ntCreate: UInt8 = 0xA2
    }

    private enum Status {
        static let bufferOverflow: UInt32 = 0x8000_0005, noSuchFile: UInt32 = 0xC000_000F, endOfFile: UInt32 = 0xC000_0011
        static let moreProcessing: UInt32 = 0xC000_0016
    }

    private struct Reply {
        let raw: Data
        let words: Data
        let bytes: Data
        var tid: UInt16 { smb1u16(raw, 24) }
        var uid: UInt16 { smb1u16(raw, 28) }
    }

    private func call(_ command: UInt8, words: Data, bytes: Data, allowing allowed: Set<UInt32> = []) async throws -> Reply {
        try await reply(send(command, words: words, bytes: bytes), allowing: allowed)
    }

    private func send(_ command: UInt8, words: Data, bytes: Data) async throws -> UInt16 {
        mid = mid >= 0xFFF0 ? 1 : mid + 1
        var message = AlohaSMB1Writer()
        message.append(Data([0xFF, 0x53, 0x4D, 0x42])); message.u8(command); message.u32(0); message.u8(0x18); message.u16(flags2)
        message.u16(0); message.u64(0); message.u16(0); message.u16(tid); message.u16(0xFEFF); message.u16(uid); message.u16(mid)
        message.u8(UInt8(words.count / 2)); message.append(words); message.u16(UInt16(clamping: bytes.count)); message.append(bytes)
        var data = message.data
        if let signingKey {
            // MD5 of the key and the message with the sequence number where the signature goes; its first 8 bytes.
            var number = AlohaSMB1Writer()
            number.u32(sequence); number.u32(0)
            data.replaceSubrange(14..<22, with: number.data)
            data.replaceSubrange(14..<22, with: Data(MD5.digest(signingKey + data).prefix(8)))
            sequence &+= 2
        }
        let length = data.count
        try await write(Data([0, UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)]) + data)
        return mid
    }

    private func reply(_ mid: UInt16, allowing allowed: Set<UInt32> = []) async throws -> Reply {
        while true {
            let raw = try await frame()
            guard raw.count >= 35, raw.prefix(4) == Data([0xFF, 0x53, 0x4D, 0x42]) else { throw AlohaSMB1Status.malformed }
            // Anything else (an oplock break) isn't the answer.
            guard smb1u16(raw, 30) == mid else { continue }
            let status = smb1u16(raw, 10) & 0x4000 != 0 ? smb1u32(raw, 5) : Self.ntStatus(errorClass: raw[raw.startIndex + 5], code: smb1u16(raw, 7))
            if status >= 0xC000_0000, !allowed.contains(status) { throw AlohaSMB1Status(code: status) }
            let end = 33 + Int(raw[raw.startIndex + 32]) * 2
            guard raw.count >= end + 2 else { throw AlohaSMB1Status.malformed }
            let count = Int(smb1u16(raw, end))
            return Reply(raw: raw, words: Data(raw[(raw.startIndex + 33)..<(raw.startIndex + end)]),
                         bytes: Data(raw[(raw.startIndex + end + 2)..<(raw.startIndex + min(raw.count, end + 2 + count))]))
        }
    }

    /// Old servers answer with DOS error classes; the ones that matter here as NT statuses.
    static func ntStatus(errorClass: UInt8, code: UInt16) -> UInt32 {
        switch (errorClass, code) {
        case (0, _): 0
        case (1, 2): 0xC000_0034
        case (1, 3): 0xC000_003A
        case (1, 5), (2, 4): 0xC000_0022
        case (1, 18): 0x8000_0006
        case (2, 2): 0xC000_006D
        case (2, 6): 0xC000_00CC
        default: 0xC000_0001
        }
    }

    // MARK: Socket

    private func connect() async throws {
        let ready = AlohaSMBOneShot<Bool>()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready: ready.resume(.success(true))
            case .waiting(let error), .failed(let error): ready.resume(.failure(error))
            case .cancelled: ready.resume(.failure(AlohaSMBTransport()))
            default: break
            }
        }
        connection.start(queue: queue)
        _ = try await ready.value()
    }

    private func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// The next SMB message; keep-alives are skipped.
    private func frame() async throws -> Data {
        while true {
            let header = [UInt8](try await receive(4))
            let length = Int(header[1]) << 16 | Int(header[2]) << 8 | Int(header[3])
            let body = length > 0 ? try await receive(length) : Data()
            if header[0] == 0 { return body }
        }
    }

    private func receive(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count { continuation.resume(returning: Data(data)) }
                else { continuation.resume(throwing: error ?? AlohaSMBTransport()) }
            }
        }
    }
}

struct AlohaSMB1Writer {
    var data = Data()
    mutating func u8(_ value: UInt8) { data.append(value) }
    mutating func smb1u16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func smb1u32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func smb1u64(_ value: UInt64) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func append(_ bytes: Data) { data += bytes }
    mutating func align(_ size: Int) { while data.count % size != 0 { data.append(0) } }
}

/// NDR as srvsvc answers: little-endian, conformant varying strings aligned to 4 bytes.
private struct AlohaSMB1NDRReader {
    let data: Data
    var offset = 0

    mutating func smb1u32() -> UInt32 {
        defer { offset += 4 }
        return AlohaSMB1Bytes.u32(data, offset)
    }

    mutating func smb1string() -> String {
        offset = (offset + 3) & ~3
        _ = smb1u32(); _ = smb1u32()
        let length = Int(smb1u32()) * 2
        guard length >= 0, offset + length <= data.count else { offset = data.count; return "" }
        defer { offset += length }
        return AlohaSMB1Bytes.string(Data(data[(data.startIndex + offset)..<(data.startIndex + offset + length)]), unicode: true)
    }
}

/// Little-endian reads that give 0 past the end, so a short or odd answer can't crash.
enum AlohaSMB1Bytes {
    static private func smb1u16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        let i = data.startIndex + offset
        return UInt16(data[i]) | UInt16(data[i + 1]) << 8
    }

    static func smb1u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(smb1u16(data, offset)) | UInt32(smb1u16(data, offset + 2)) << 16
    }

    static func smb1u64(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        return UInt64(smb1u32(data, offset)) | UInt64(smb1u32(data, offset + 4)) << 32
    }

    /// UTF-16LE (or ASCII) up to its first NUL.
    static func smb1string(_ data: Data, unicode: Bool) -> String {
        let bytes = [UInt8](data)
        guard unicode else { return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
        let units = stride(from: 0, to: bytes.count - 1, by: 2).map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 }
        return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
    }
}

private func smb1u16(_ data: Data, _ offset: Int) -> UInt16 { AlohaSMB1Bytes.u16(data, offset) }
private func smb1u32(_ data: Data, _ offset: Int) -> UInt32 { AlohaSMB1Bytes.u32(data, offset) }
private func smb1u64(_ data: Data, _ offset: Int) -> UInt64 { AlohaSMB1Bytes.u64(data, offset) }
private func smb1string(_ data: Data, unicode: Bool) -> String { AlohaSMB1Bytes.string(data, unicode: unicode) }
private func smb1utf16(_ text: String) -> Data { Data(text.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }) }
private func smb1utf16z(_ text: String) -> Data { smb1utf16(text) + [0, 0] }

/// What NTLM needs, over this file's own MD4/HMAC-MD5
/// (SMB1.swift:622-671 `NTLMCrypto`, without RC4: no key
/// exchange is offered, see the client header).
enum AlohaSMB1Crypto {
    static func randomBytes(count: Int) -> Data { Data(alohaSMBRandomBytes(count)) }
    static func hmacMD5(key: Data, data: Data) -> Data {
        Data(AlohaSMBHMAC.md5(key: [UInt8](key), message: [UInt8](data)))
    }
    static func md4(_ data: Data) -> Data { Data(AlohaSMBMD4.digest(data)) }
}

#endif
