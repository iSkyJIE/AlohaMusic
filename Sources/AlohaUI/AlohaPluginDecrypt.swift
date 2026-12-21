import Foundation
import zlib

// MARK: - `coda.decrypt` (lyrics)
//
// Ported from Coda 0.1.6 (575e364):
// - `AlohaContentDecryption`: the lyrics half of
//   `Sources/Coda/Core/Decryption/ContentDecryption.swift`
//   (`LyricScheme` :24-31, `Failure` :33-44, lyrics entry
//   :130-160). The audio schemes (QMC / Qishui encrypted
//   streams, :16-22) are NOT ported: Aloha's player cannot
//   decrypt them, so `schemes()` reports no audio scheme
//   rather than claiming one it cannot play (stated gap).
// - `AlohaKRCDecryptor` / `AlohaLRCXTiming`:
//   `LyricDecryption.swift:1-45` verbatim apart from names
//   (`lyricResponse`, :47-77, stays behind: it builds Coda's
//   `LyricResponse`; Aloha's model conversion is
//   `AlohaPluginModels.lyrics`).
// - `AlohaQQMusicLyricDecoder`:
//   `QQMusicLyricDecoder.swift:1-104` verbatim apart from names.
// - `AlohaQQMusicModifiedDES`:
//   `QQMusicModifiedDES.swift:1-227` verbatim apart from names.

/// The lyric schemes a plugin may ask the host to open
/// (`coda.decrypt.lyrics(scheme, payload)`).
enum AlohaContentDecryption {
    /// Encrypted lyrics Aloha can read.
    enum LyricScheme: String, CaseIterable, Sendable {
        /// QQ Music QRC: hex → modified triple DES → zlib.
        case qrc
        /// KuGou KRC: base64 → `krc1` → XOR → zlib.
        case krc
    }

    enum Failure: LocalizedError, Equatable {
        case unsupportedScheme(String)
        case invalidPayload(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedScheme(let scheme): return String(format: L.string("plugin.error.decryptScheme"), scheme)
            case .invalidPayload(let scheme): return String(format: L.string("plugin.error.decryptPayload"), scheme)
            }
        }
    }

    /// The lyric text of an encrypted payload.
    static func lyrics(_ scheme: LyricScheme, _ payload: String) throws -> String {
        let text: String?
        switch scheme {
        case .qrc: text = AlohaQQMusicLyricDecoder.decode(payload)
        case .krc: text = AlohaKRCDecryptor.decrypt(payload)
        }
        guard let text else { throw Failure.invalidPayload(scheme.rawValue) }
        return text
    }

    /// `lyrics(scheme, payload)` for a scheme named by a plugin.
    static func lyrics(scheme name: String, _ payload: String) throws -> String {
        guard let scheme = LyricScheme(rawValue: name) else { throw Failure.unsupportedScheme(name) }
        return try lyrics(scheme, payload)
    }

    /// The factors of a Kuwo / Bodian `lrcx` lyric, from its `[kuwo:NN]` tag.
    static func lrcxFactors(in content: String) -> Int { AlohaLRCXTiming.factors(in: content) }

    /// A word's real start and duration in a Kuwo / Bodian `lrcx` lyric.
    static func lrcxWordTiming(_ a: Int, _ b: Int, factors: Int) -> (start: Int, duration: Int)? {
        AlohaLRCXTiming.decode(a, b, factors: factors)
    }

    /// Every scheme, by kind, for `coda.decrypt.schemes()`.
    /// Audio is empty: see the file header.
    static var schemes: [String: [String]] {
        ["audio": [], "lyrics": LyricScheme.allCases.map(\.rawValue) + ["lrcx"]]
    }
}


/// KuGou's KRC lyric container: base64 → `krc1` magic → fixed-key XOR → zlib.
enum AlohaKRCDecryptor {
    private static let magic: [UInt8] = [0x6b, 0x72, 0x63, 0x31]
    private static let key: [UInt8] = [0x40, 0x47, 0x61, 0x77, 0x5e, 0x32, 0x74, 0x47, 0x51, 0x36, 0x31, 0x2d, 0xce, 0xd2, 0x6e, 0x69]

    /// The KRC text, or nil when `base64` is not a KRC container.
    static func decrypt(_ base64: String) -> String? {
        guard let data = Data(base64Encoded: base64), data.starts(with: magic) else { return nil }
        let compressed = data.dropFirst(4).enumerated().map { $0.element ^ key[$0.offset % key.count] }
        var output = [UInt8](repeating: 0, count: 4 * 1024 * 1024)
        var size = uLongf(output.count)
        let status = compressed.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { out in
                uncompress(out.baseAddress!, &size, input.baseAddress!, uLong(compressed.count))
            }
        }
        guard status == Z_OK else { return nil }
        return String(bytes: output.prefix(Int(size)), encoding: .utf8)
    }
}

/// Kuwo / Bodian `lrcx` word timing: each word's `<a,b>` pair is obfuscated
/// with factors stored as an octal `[kuwo:NN]` tag:
/// start = |a+b|/(2·s), duration = |a−b|/(2·d).
enum AlohaLRCXTiming {
    /// The factors of a lyric, from its `[kuwo:NN]` tag (11 when absent).
    static func factors(in content: String) -> Int {
        content.firstMatch(of: #/\[kuwo:([0-7]+)\]/#).flatMap { Int($0.output.1, radix: 8) } ?? 11
    }

    static func decode(_ a: Int, _ b: Int, factors: Int) -> (start: Int, duration: Int)? {
        let startFactor = factors / 10, durationFactor = factors % 10
        guard startFactor != 0, durationFactor != 0 else { return nil }
        return (abs((a + b) / (2 * startFactor)), abs((a - b) / (2 * durationFactor)))
    }
}

// SPDX-License-Identifier: GPL-3.0-only
// Adapted from youshen2/MeloX, commit a41ea0e1e1fa69fb543d827b853fe3aff5420951.
// Source: MeloX/Core/Lyrics/AlohaQQMusicLyricDecoder.swift
// Changes: prefixed types for Coda and Swift 5 compatibility.

enum AlohaQQMusicLyricDecoder {
    static func decode(_ encryptedHex: String) -> String? {
        guard !encryptedHex.isEmpty,
              let encrypted = data(fromHex: encryptedHex),
              let decrypted = AlohaQQMusicModifiedDES.decrypt(encrypted),
              let inflated = decompressZlib(decrypted),
              let source = String(data: inflated, encoding: .utf8) else {
            return nil
        }

        if let content = lyricContent(in: source, type: "1")
            ?? lyricContent(in: source, type: "0") {
            return decodeXMLEntities(content)
        }
        return source.first == "[" ? source : nil
    }

    private static func decompressZlib(_ data: Data) -> Data? {
        var stream = z_stream()
        let initialization = zlib.inflateInit_(
            &stream,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initialization == Z_OK else { return nil }
        defer { zlib.inflateEnd(&stream) }

        return data.withUnsafeBytes { inputBytes in
            stream.next_in = UnsafeMutablePointer<Bytef>(
                mutating: inputBytes.bindMemory(to: Bytef.self).baseAddress
            )
            stream.avail_in = uInt(data.count)
            var result = Data()
            let bufferSize = 64 * 1_024
            var buffer = [UInt8](repeating: 0, count: bufferSize)
            var status: Int32 = Z_OK

            repeat {
                let written = buffer.withUnsafeMutableBytes { outputBytes in
                    stream.next_out = outputBytes
                        .bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(bufferSize)
                    status = zlib.inflate(&stream, Z_NO_FLUSH)
                    return bufferSize - Int(stream.avail_out)
                }
                result.append(contentsOf: buffer.prefix(written))
            } while status == Z_OK

            return status == Z_STREAM_END ? result : nil
        }
    }

    private static func data(fromHex value: String) -> Data? {
        guard value.count.isMultiple(of: 2) else { return nil }
        var result = Data(capacity: value.count / 2)
        var index = value.startIndex
        while index < value.endIndex {
            let next = value.index(index, offsetBy: 2)
            guard let byte = UInt8(value[index..<next], radix: 16) else {
                return nil
            }
            result.append(byte)
            index = next
        }
        return result
    }

    private static func lyricContent(
        in source: String,
        type: String
    ) -> String? {
        let pattern = #"<Lyric_1\s+LyricType=\""#
            + NSRegularExpression.escapedPattern(for: type)
            + #"\"\s+LyricContent=\"(.*?)\"\s*/>"#
        guard let expression = try? NSRegularExpression(
            pattern: pattern,
            options: [.dotMatchesLineSeparators]
        ),
        let match = expression.firstMatch(
            in: source,
            range: NSRange(source.startIndex..., in: source)
        ),
        let range = Range(match.range(at: 1), in: source) else {
            return nil
        }
        return String(source[range])
    }

    private static func decodeXMLEntities(_ source: String) -> String {
        source
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

// SPDX-License-Identifier: GPL-3.0-only
// Adapted from youshen2/MeloX, commit a41ea0e1e1fa69fb543d827b853fe3aff5420951.
// Source: MeloX/Core/Lyrics/AlohaQQMusicModifiedDES.swift
// Changes: prefixed types for Coda and Swift 5 compatibility.

/// QQ Music QRC uses a legacy DES implementation whose S-box contains two
/// values that differ from standardized DES. They must remain unchanged for
/// compatibility with the encrypted lyric payload.
enum AlohaQQMusicModifiedDES {
    static func decrypt(_ data: Data) -> Data? {
        guard data.count.isMultiple(of: 8) else { return nil }
        let source = [UInt8](data)
        var result = [UInt8](repeating: 0, count: source.count)
        for offset in stride(from: 0, to: source.count, by: 8) {
            // Each pass took and gave back word-reversed bytes, so the three
            // chain on the 64-bit value directly.
            var value = uint64(wordReversed(Array(source[offset..<(offset + 8)])))
            value = crypt(value, roundKeys: schedules[0])
            value = crypt(value, roundKeys: schedules[1])
            value = crypt(value, roundKeys: schedules[2])
            result.replaceSubrange(offset..<(offset + 8), with: wordReversed(bytes(value)))
        }
        return Data(result)
    }

    /// The three fixed keys' round keys, in the order each pass applies them
    /// (decrypt, encrypt, decrypt). Built once: deriving them for every block
    /// was most of the work of decoding a lyric.
    private static let schedules: [[UInt64]] = [
        makeRoundKeys(uint64(wordReversed(Array("!@#)(NHL".utf8)))).reversed(),
        makeRoundKeys(uint64(wordReversed(Array("123ZXC!@".utf8)))),
        makeRoundKeys(uint64(wordReversed(Array("!@#)(*$%".utf8)))).reversed(),
    ]

    private static func crypt(_ input: UInt64, roundKeys: [UInt64]) -> UInt64 {
        let initial = initialLookup.apply(input)
        var left = UInt32(truncatingIfNeeded: initial >> 32)
        var right = UInt32(truncatingIfNeeded: initial)

        for roundKey in roundKeys {
            let previousRight = right
            right = left ^ function(right, roundKey: roundKey)
            left = previousRight
        }

        let swapped = (UInt64(right) << 32) | UInt64(left)
        return finalLookup.apply(swapped)
    }

    /// A bit permutation as one table per input byte: each bit moves on its
    /// own, so permuting a value is the OR of its bytes' permutations.
    private struct ByteLookup {
        private let tables: [UInt64]
        private let byteCount: Int

        init(inputWidth: Int, table: [Int]) {
            byteCount = inputWidth / 8
            var tables = [UInt64](repeating: 0, count: byteCount * 256)
            for byte in 0..<byteCount {
                let shift = UInt64(inputWidth - 8 * (byte + 1))
                for value in 0..<256 {
                    tables[byte * 256 + value] =
                        AlohaQQMusicModifiedDES.permute(UInt64(value) << shift, inputWidth: inputWidth, table: table)
                }
            }
            self.tables = tables
        }

        func apply(_ value: UInt64) -> UInt64 {
            tables.withUnsafeBufferPointer { tables in
                var result: UInt64 = 0
                var byte = 0
                while byte < byteCount {
                    let shift = UInt64(8 * (byteCount - 1 - byte))
                    result |= tables[byte * 256 + Int((value >> shift) & 0xFF)]
                    byte += 1
                }
                return result
            }
        }
    }

    private static let initialLookup = ByteLookup(inputWidth: 64, table: initialPermutation)
    private static let finalLookup = ByteLookup(inputWidth: 64, table: finalPermutation)
    private static let expansionLookup = ByteLookup(inputWidth: 32, table: expansion)
    private static let functionLookup = ByteLookup(inputWidth: 32, table: functionPermutation)

    private static func makeRoundKeys(_ key: UInt64) -> [UInt64] {
        let selected = permute(key, inputWidth: 64, table: keyPermutation)
        var left = UInt32((selected >> 28) & 0x0FFF_FFFF)
        var right = UInt32(selected & 0x0FFF_FFFF)
        return rotations.map { rotation in
            left = rotate28(left, by: rotation)
            right = rotate28(right, by: rotation)
            return compressedKey(left: left, right: right)
        }
    }

    private static func compressedKey(
        left: UInt32,
        right: UInt32
    ) -> UInt64 {
        keyCompression.enumerated().reduce(into: UInt64(0)) {
            result, entry in
            result <<= 1
            if entry.offset < 24 {
                result |= UInt64(
                    (left >> UInt32(28 - entry.element)) & 1
                )
            } else {
                // The QQ client historically subtracts 27 instead of 28
                // when indexing the D half of PC-2. Preserve that quirk.
                let position = entry.element - 27
                if position <= 28 {
                    result |= UInt64(
                        (right >> UInt32(28 - position)) & 1
                    )
                }
            }
        }
    }

    private static func function(
        _ value: UInt32,
        roundKey: UInt64
    ) -> UInt32 {
        let expanded = expansionLookup.apply(UInt64(value)) ^ roundKey
        var substituted: UInt32 = 0
        for boxIndex in 0..<8 {
            let shift = 42 - boxIndex * 6
            let value = Int((expanded >> UInt64(shift)) & 0x3F)
            let row = ((value & 0x20) >> 4) | (value & 1)
            let column = (value >> 1) & 0x0F
            substituted = (substituted << 4)
                | UInt32(sBoxes[boxIndex][row * 16 + column])
        }
        return UInt32(truncatingIfNeeded: functionLookup.apply(UInt64(substituted)))
    }

    private static func permute(
        _ value: UInt64,
        inputWidth: Int,
        table: [Int]
    ) -> UInt64 {
        table.reduce(into: UInt64(0)) { result, position in
            result <<= 1
            result |= (value >> UInt64(inputWidth - position)) & 1
        }
    }

    private static func rotate28(_ value: UInt32, by amount: Int) -> UInt32 {
        ((value << amount) | (value >> (28 - amount))) & 0x0FFF_FFFF
    }

    private static func wordReversed(_ bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            result.append(
                contentsOf: bytes[offset..<min(offset + 4, bytes.count)].reversed()
            )
        }
        return result
    }

    private static func uint64(_ bytes: [UInt8]) -> UInt64 {
        bytes.reduce(into: UInt64(0)) { result, byte in
            result = (result << 8) | UInt64(byte)
        }
    }

    private static func bytes(_ value: UInt64) -> [UInt8] {
        (0..<8).map { index in
            UInt8(truncatingIfNeeded: value >> UInt64((7 - index) * 8))
        }
    }

    private static let rotations = [
        1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1,
    ]
    private static let initialPermutation = [
        58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4,
        62, 54, 46, 38, 30, 22, 14, 6, 64, 56, 48, 40, 32, 24, 16, 8,
        57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
        61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7,
    ]
    private static let finalPermutation = [
        40, 8, 48, 16, 56, 24, 64, 32, 39, 7, 47, 15, 55, 23, 63, 31,
        38, 6, 46, 14, 54, 22, 62, 30, 37, 5, 45, 13, 53, 21, 61, 29,
        36, 4, 44, 12, 52, 20, 60, 28, 35, 3, 43, 11, 51, 19, 59, 27,
        34, 2, 42, 10, 50, 18, 58, 26, 33, 1, 41, 9, 49, 17, 57, 25,
    ]
    private static let keyPermutation = [
        57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18,
        10, 2, 59, 51, 43, 35, 27, 19, 11, 3, 60, 52, 44, 36,
        63, 55, 47, 39, 31, 23, 15, 7, 62, 54, 46, 38, 30, 22,
        14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 28, 20, 12, 4,
    ]
    private static let keyCompression = [
        14, 17, 11, 24, 1, 5, 3, 28, 15, 6, 21, 10,
        23, 19, 12, 4, 26, 8, 16, 7, 27, 20, 13, 2,
        41, 52, 31, 37, 47, 55, 30, 40, 51, 45, 33, 48,
        44, 49, 39, 56, 34, 53, 46, 42, 50, 36, 29, 32,
    ]
    private static let expansion = [
        32, 1, 2, 3, 4, 5, 4, 5, 6, 7, 8, 9,
        8, 9, 10, 11, 12, 13, 12, 13, 14, 15, 16, 17,
        16, 17, 18, 19, 20, 21, 20, 21, 22, 23, 24, 25,
        24, 25, 26, 27, 28, 29, 28, 29, 30, 31, 32, 1,
    ]
    private static let functionPermutation = [
        16, 7, 20, 21, 29, 12, 28, 17, 1, 15, 23, 26, 5, 18, 31, 10,
        2, 8, 24, 14, 32, 27, 3, 9, 19, 13, 30, 6, 22, 11, 4, 25,
    ]

    private static let sBoxes = [
        [14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13],
        [15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,15,12,0,1,10,6,9,11,5,0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9],
        [10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12],
        [7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,10,13,8,9,4,5,11,12,7,2,14],
        [2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3],
        [12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13],
        [4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12],
        [13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11],
    ]
}

// MARK: - Word-timed plugin lyrics → YRC
//
// Jack 2026-12-20: 简约逐字好像没接入. The karaoke renderer
// was wired, but plugin QRC/KRC/lrcx word timing was dropped
// here — decrypted text landed in `lrc`, which the LRC parser
// cannot read (`[start,dur]word(start,dur)` carries no
// `[mm:ss]` stamp), so QQ/KuGou/Kuwo plugin lyrics never
// carried `words`. Ported from Coda (Wow-CaiCai/Coda):
// `QRCLyricNormalizer.swift:9-51`,
// `AlternativeLyricsAPI.parseKRC` (`:465-508`),
// `LRCXTiming.lyricResponse` (`LyricDecryption.swift:47-77`),
// adapted to return Aloha's (lrc, translation, yrc) triple.

/// Converts QQ's `text(start,duration)` word layout into the
/// NetEase-style `(start,duration,0)text` layout `LyricParser`
/// consumes (Coda `QRCLyricNormalizer`, verbatim).
enum AlohaQRCLyricNormalizer {
    static func normalize(_ source: String) -> String {
        source.split(whereSeparator: \.isNewline).compactMap { rawLine in
            normalizeLine(String(rawLine))
        }.joined(separator: "\n")
    }

    private static func normalizeLine(_ line: String) -> String? {
        let range = NSRange(line.startIndex..., in: line)
        guard let lineMatch = lineExpression.firstMatch(in: line, range: range),
              let startRange = Range(lineMatch.range(at: 1), in: line),
              let durationRange = Range(lineMatch.range(at: 2), in: line),
              let contentRange = Range(lineMatch.range(at: 3), in: line) else {
            return nil
        }
        let content = String(line[contentRange])
        let matches = wordExpression.matches(
            in: content,
            range: NSRange(content.startIndex..., in: content)
        )
        guard !matches.isEmpty else { return line }

        let words = matches.compactMap { match -> String? in
            guard let textRange = Range(match.range(at: 1), in: content),
                  let startRange = Range(match.range(at: 2), in: content),
                  let durationRange = Range(match.range(at: 3), in: content) else {
                return nil
            }
            let text = String(content[textRange])
            guard !text.isEmpty else { return nil }
            return "(\(content[startRange]),\(content[durationRange]),0)\(text)"
        }.joined()
        guard !words.isEmpty else { return nil }
        return "[\(line[startRange]),\(line[durationRange])]\(words)"
    }

    private static let lineExpression = try! NSRegularExpression(
        pattern: #"^\[(\d+),(\d+)\](.*)$"#
    )
    private static let wordExpression = try! NSRegularExpression(
        pattern: #"([^()]*)\((\d+),(\d+)\)"#
    )
}

/// KuGou KRC text → (lrc, translation, yrc): each
/// `[start,dur]<offset,dur,0>word…` line becomes an LRC line
/// plus a YRC line; `[language:]` type-1 rows are the
/// translation, aligned by lyric-line index including empty
/// placeholders (Coda `AlternativeLyricsAPI.parseKRC` +
/// `krcTranslations`, `:465-508`).
enum AlohaKRCLyrics {
    static func parse(_ text: String) -> (lrc: String, translation: String?, yrc: String?) {
        let translations = krcTranslations(text)
        var lrc: [String] = [], yrc: [String] = [], translatedLRC: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\u{feff}", with: "")
            guard let head = line.firstMatch(of: #/^\[(\d+),(\d+)\]/#),
                  let start = Int(head.output.1) else { continue }
            let words = line.matches(of: #/<(\d+),(\d+),\d+>(.*?)(?=<\d+,\d+,\d+>|$)/#)
            guard !words.isEmpty else { continue }
            let plain = words.map { String($0.output.3) }.joined()
            let timestamp = String(format: "[%02d:%02d.%03d]",
                                   start / 60000, start / 1000 % 60, start % 1000)
            let lineIndex = lrc.count
            if lineIndex < translations.count,
               let translation = translations[lineIndex],
               !translation.isEmpty, translation != "//" {
                translatedLRC.append(timestamp + translation)
            }
            lrc.append(timestamp + plain)
            let timed = words.compactMap { word -> String? in
                guard let offset = Int(word.output.1), offset <= Int.max - start else { return nil }
                return "(\(start + offset),\(word.output.2),0)\(word.output.3)"
            }
            guard timed.count == words.count else { continue }
            yrc.append("[\(start),\(head.output.2)]\(timed.joined())")
        }
        return (lrc.joined(separator: "\n"),
                translatedLRC.isEmpty ? nil : translatedLRC.joined(separator: "\n"),
                yrc.isEmpty ? nil : yrc.joined(separator: "\n"))
    }

    private static func krcTranslations(_ text: String) -> [String?] {
        guard let tag = text.range(of: "[language:"),
              let end = text[tag.upperBound...].firstIndex(of: "]"),
              let data = Data(base64Encoded: String(text[tag.upperBound..<end])),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let translation = content.first(where: { ($0["type"] as? Int) == 1 }),
              let rows = translation["lyricContent"] as? [Any] else { return [] }
        return rows.map { row in
            ((row as? [Any])?.first as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Kuwo / Bodian `lrcx` text → (lrc, translation, yrc): a
/// repeated timestamp carries that line's translation; any
/// line without word tags voids the word timing whole (Coda
/// `LRCXTiming.lyricResponse`, `LyricDecryption.swift:47-77`).
enum AlohaLRCXLyrics {
    static func parse(_ content: String) -> (lrc: String, translation: String?, yrc: String?) {
        let factors = AlohaLRCXTiming.factors(in: content)
        var lrc: [String] = [], translation: [String] = [], yrc: [String] = []
        var seenTimes = Set<Int>()
        var wordTiming = true
        for raw in content.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let head = line.firstMatch(of: #/^\[(\d+):(\d+(?:\.\d+)?)\]/#),
                  let minutes = Int(head.output.1),
                  let seconds = Double(head.output.2) else { continue }
            let start = minutes * 60_000 + Int((seconds * 1000).rounded())
            let body = String(line[head.range.upperBound...])
            let words = body.matches(of: #/<(-?\d+),(-?\d+)>([^<]*)/#)
            let plain = words.isEmpty ? body : words.map { String($0.output.3) }.joined()
            let stamp = String(line[head.range])
            if !seenTimes.insert(start).inserted {
                if !plain.trimmingCharacters(in: .whitespaces).isEmpty {
                    translation.append(stamp + plain)
                }
                continue
            }
            lrc.append(stamp + plain)
            guard wordTiming, !words.isEmpty else {
                if words.isEmpty && !plain.isEmpty { wordTiming = false }
                continue
            }
            var timed: [String] = []
            var end = start
            for word in words {
                guard let a = Int(word.output.1), let b = Int(word.output.2),
                      let timing = AlohaLRCXTiming.decode(a, b, factors: factors) else {
                    wordTiming = false
                    break
                }
                timed.append("(\(start + timing.start),\(timing.duration),0)\(word.output.3)")
                end = max(end, start + timing.start + timing.duration)
            }
            if wordTiming, !timed.isEmpty {
                yrc.append("[\(start),\(end - start)]\(timed.joined())")
            }
        }
        return (lrc.joined(separator: "\n"),
                translation.isEmpty ? nil : translation.joined(separator: "\n"),
                wordTiming && !yrc.isEmpty ? yrc.joined(separator: "\n") : nil)
    }
}
