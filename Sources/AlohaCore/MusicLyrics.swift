import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Lyrics (Yingxia `MusicLyrics` / `MusicOnlineTTML` /
// `MusicTimedLyrics` / `MusicLyricsChoice`, adapted)
//
// Jack 2026-12-14 15:44 HST: 宿主目录按映匣恢复 — QQ / NetEase /
// Kuwo lyric endpoints are host catalog again (`OnlineLyrics`
// below, Yingxia MusicLyrics.swift), gated by the UI layer on
// the added official source / 官方源 plugin card, with a real
// platform plugin's `lyrics@1.getLyrics` still preferred. The
// UI injects the choice into `LyricsLoader` /
// `MusicLyricsSearch` as `lyricFetch` + catalogs. The other lyric sources are the
// listener's own lyrics server (`MusicLyricsAPI.swift`), a
// local/server song's own lyric (saved / own-library paths in
// the UI layer), a user-pasted mirrored lyric, an imported
// TTML file, and — only when the user enabled it in settings
// (`onlineTTMLLyrics`) — the AMLL TTML DB (`TTMLLyricsSource`
// below, official service `https://api.amll.dev/v1/lyrics` or
// a `%s`/`%p` mirror), parsed by `LyricParser.parseTTML`.
// Any TTML failure silently falls back to the plugin lyric.
//
// A user-pasted or corrected lyric ("mirror") always wins over
// the online lyric for that track and is stored locally.

/// One lyric line: when it starts, what it says, and (for
/// enhanced LRC) when each word in it starts.
public struct LyricLine: Codable, Sendable, Equatable {
    public var time: Double
    public var text: String
    /// Explicit end of a TTML/YRC/QRC line; absent in legacy LRC
    /// downloads (Yingxia `MusicLyricLine.endTime`).
    public var endTime: Double?
    /// Translation line, matched from the catalog's translation
    /// lyric (QQ `trans`, NetEase `tlyric`) by nearest time
    /// (Yingxia `MusicLyricLine.translation`).
    public var translation: String?
    /// Word timings inside the line, in order. Empty for plain LRC.
    public var words: [LyricWord]

    public init(time: Double, text: String, endTime: Double? = nil, translation: String? = nil, words: [LyricWord] = []) {
        self.time = time
        self.text = text
        self.endTime = endTime
        self.translation = translation
        self.words = words
    }
}

public struct LyricWord: Codable, Sendable, Equatable {
    public var time: Double
    /// Explicit end of the word (YRC/QRC); absent in LRC, where a
    /// word ends when the next one starts.
    public var endTime: Double?
    public var text: String

    public init(time: Double, endTime: Double? = nil, text: String) {
        self.time = time
        self.endTime = endTime
        self.text = text
    }
}

/// A whole lyric: timed lines plus where it came from
/// ("QQ" / "NetEase" / "Kuwo"). Mirrored (user-pasted) lyrics
/// carry `isMirrored` and an empty label — the UI localizes
/// their source name itself, since the core has no localization.
public struct Lyrics: Codable, Sendable, Equatable {
    public var lines: [LyricLine]
    /// Human source label, for the Now Playing footer.
    public var sourceLabel: String
    /// True for a user-pasted/corrected lyric from the mirror store.
    public var isMirrored: Bool
    /// False for unsynced lyrics (plain text, every line at time
    /// 0 — Yingxia `MusicLyrics.synced`): the panel shows them
    /// without a highlight or auto-scroll.
    public var synced: Bool
    /// True when source itself carried per-word timings, before estimated fill.
    public var hasRealWordTimings: Bool

    public init(lines: [LyricLine], sourceLabel: String, isMirrored: Bool = false, synced: Bool = true) {
        // Jack 2026-12-20: a lyric that is word-timed on some
        // lines and plain on others read as broken ("一句有逐字
        // 下一句没有"). Lines without word timings in an
        // otherwise word-timed lyric get synthesized timings
        // spread over the line (see `fillingWordTimings`), so
        // every sung line sweeps. Yingxia itself never
        // synthesizes (`MusicLyrics.swift:11-12`, words nil for
        // line-only lyrics); this is Jack's deviation.
        self.hasRealWordTimings = lines.contains { $0.words.count > 1 }
        self.lines = synced ? LyricParser.fillingWordTimings(lines) : lines
        self.sourceLabel = sourceLabel
        self.isMirrored = isMirrored
        self.synced = synced
    }

    private enum CodingKeys: String, CodingKey {
        case lines, sourceLabel, isMirrored, synced, hasRealWordTimings
    }

    /// Cached lyrics (DownloadsStore) decode through here, so
    /// the word-timing fill applies to them too, not only to
    /// freshly parsed lyrics.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLines = try container.decode([LyricLine].self, forKey: .lines)
        sourceLabel = try container.decode(String.self, forKey: .sourceLabel)
        isMirrored = try container.decodeIfPresent(Bool.self, forKey: .isMirrored) ?? false
        synced = try container.decodeIfPresent(Bool.self, forKey: .synced) ?? true
        hasRealWordTimings = try container.decodeIfPresent(Bool.self, forKey: .hasRealWordTimings)
            ?? decodedLines.contains { $0.words.count > 1 }
        lines = synced ? LyricParser.fillingWordTimings(decodedLines) : decodedLines
    }

    /// The line playing at `time` (the last line whose start is
    /// at or before it), or nil before the first line. Pure.
    public func lineIndex(at time: Double) -> Int? {
        var found: Int?
        for (index, line) in lines.enumerated() {
            if line.time <= time { found = index } else { break }
        }
        return found
    }

    /// Whether any line carries a non-empty translation — the
    /// gate for the player's translation button (Coda
    /// `NowPlayingView.swift:1114-1120` `hasLyricsTranslation`).
    public var hasTranslation: Bool {
        lines.contains { line in
            guard let translation = line.translation else { return false }
            return !translation.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// This lyric with translations merged in from `donor`
    /// (see `LyricParser.mergingTranslation`); sung text, word
    /// timings and source label stay this lyric's own.
    public func mergingTranslation(from donor: Lyrics) -> Lyrics {
        var merged = self
        merged.lines = LyricParser.mergingTranslation(lines, from: donor.lines)
        return merged
    }
}

// MARK: - LRC parsing

public enum LyricParser {
    /// Parse LRC text into timed lines. Handles: `[mm:ss.xx]`
    /// (and `[mm:ss]`), multiple tags on one line (the line is
    /// repeated at each time), `[offset:+/-ms]`, metadata tags
    /// (`[ti:]` etc., skipped), blank lines (skipped), and
    /// enhanced-LRC word tags `<mm:ss.xx>word` inside a line
    /// (word timings kept; the tags themselves are stripped from
    /// the displayed text). Lines are sorted by time. Pure,
    /// covered by tests.
    ///
    /// Yingxia's rules (`MusicLyrics.parse`,
    /// `MusicLyrics.swift:93-133`): the `[offset:]` is
    /// SUBTRACTED from the times (never added), clamped at 0;
    /// text without stamps becomes unsynced lyrics (time 0)
    /// instead of being dropped; and the opening run of credit
    /// lines (title, "Role: Name") is stripped — catalogs open
    /// with the title and credits as timed lines, and they are
    /// not sung.
    public static func parseLRC(_ text: String) -> [LyricLine] {
        parseLRCWithSync(text).lines
    }

    /// `parseLRC` plus whether the result is synced: false when
    /// the text carried no time stamps at all (plain lines at
    /// time 0 — Yingxia `MusicLyrics.synced`).
    public static func parseLRCWithSync(_ text: String) -> (lines: [LyricLine], synced: Bool) {
        var offsetSeconds = 0.0
        var lines: [LyricLine] = []
        var plain: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard line.hasPrefix("[") else {
                // Text without stamps: kept as an unsynced line
                // (Yingxia keeps it; the old code dropped it).
                plain.append(line)
                continue
            }
            if line.hasPrefix("[offset:") {
                let value = line.dropFirst("[offset:".count).prefix(while: { $0 != "]" })
                if let milliseconds = Double(value) {
                    offsetSeconds = milliseconds / 1000
                }
                continue
            }
            // Collect every [mm:ss.xx] tag at the line start.
            var times: [Double] = []
            var rest = line
            while rest.hasPrefix("[") {
                guard let close = rest.firstIndex(of: "]") else { break }
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                if let seconds = timeTag(tag) {
                    times.append(seconds)
                    rest = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    break // A metadata tag ([ti:] etc.): skip the line.
                }
            }
            guard !times.isEmpty else { continue }
            let (text, words) = parseWords(rest, base: times[0])
            guard !text.isEmpty else { continue }
            for time in times {
                // Word timings are relative to the first tag; shift
                // them with the line when a line repeats at several
                // times (rare, but free to keep correct). The
                // offset is subtracted from line and words alike,
                // clamped at 0 (Yingxia `max(0, $0.time - offset)`).
                let shift = time - times[0] - offsetSeconds
                let shifted = words.map { LyricWord(time: max(0, $0.time + shift), text: $0.text) }
                lines.append(LyricLine(time: max(0, time - offsetSeconds), text: text, words: shifted))
            }
        }
        if lines.isEmpty {
            let text = plain.filter { !$0.isEmpty }
            guard !text.isEmpty else { return ([], true) }
            return (text.map { LyricLine(time: 0, text: $0) }, false)
        }
        var sorted = lines.sorted { $0.time < $1.time }
        // Strip the opening credit run: a title line, a credit
        // ("Role: Name"), or an empty stamp — only the opening
        // run, ending at the first sung line (Yingxia
        // `MusicLyrics.parse` + `isCredit`).
        if let firstSung = sorted.firstIndex(where: { !isCredit($0.text) }), firstSung > 0 {
            sorted.removeFirst(firstSung)
        }
        // Repeated empty stamps add nothing.
        sorted = sorted.enumerated().filter { $0.offset == 0 || !($0.element.text.isEmpty && sorted[$0.offset - 1].text.isEmpty) }.map(\.element)
        return (sorted, true)
    }

    /// A title line ("Song - Artist"), a credit ("Role: Name"),
    /// or an empty stamp (Yingxia `MusicLyrics.isCredit`,
    /// `MusicLyrics.swift:134-140`).
    public static func isCredit(_ text: String) -> Bool {
        let line = text.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.contains(" - ") { return true }
        // A short head followed by a colon: "词：周杰伦", "作曲: X".
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return false }
        return line.distance(from: line.startIndex, to: colon) <= 16
    }

    /// Match a translation lyric (QQ `trans`, NetEase `tlyric`)
    /// onto parsed lines: each translation line joins the
    /// original line nearest in time, within 0.35 s (Yingxia
    /// `MusicLyrics.parse`, `MusicLyrics.swift:110-122`).
    /// A translation identical to its line is not attached.
    public static func addingTranslation(_ lines: [LyricLine], translation text: String) -> [LyricLine] {
        let (translated, _) = parseLRCWithSync(text)
        let usable = translated.filter { !$0.text.isEmpty && $0.text != "//" }
        guard !usable.isEmpty else { return lines }
        return lines.map { line in
            guard !line.text.isEmpty else { return line }
            guard let match = usable.min(by: { abs($0.time - line.time) < abs($1.time - line.time) }),
                  abs(match.time - line.time) < 0.35,
                  match.text != line.text else { return line }
            var updated = line
            updated.translation = match.text
            return updated
        }
    }

    /// Merge translations from another provider's parsed lyric
    /// onto `lines`: only lines still missing a translation are
    /// filled, from the donor line nearest in time within the
    /// same 0.35 s tolerance as `addingTranslation`, and a
    /// translation identical to its line is not attached. Coda
    /// ranks every provider and gives translation-bearing
    /// lyrics a quality bonus (`LyricsMatching.swift:69-71`);
    /// Aloha keeps its chosen lyric (word timings, source) and
    /// borrows only the missing translations, so the player's
    /// translation button can appear without swapping the
    /// sung lyric. Pure, covered by tests.
    public static func mergingTranslation(_ lines: [LyricLine], from donor: [LyricLine]) -> [LyricLine] {
        let usable = donor.filter { line in
            guard let translation = line.translation else { return false }
            let trimmed = translation.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed != "//"
        }
        guard !usable.isEmpty else { return lines }
        return lines.map { line in
            guard !line.text.isEmpty,
                  line.translation?.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty ?? true,
                  let match = usable.min(by: { abs($0.time - line.time) < abs($1.time - line.time) }),
                  abs(match.time - line.time) < 0.35,
                  let translation = match.translation?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  translation != line.text else { return line }
            var updated = line
            updated.translation = translation
            return updated
        }
    }

    /// Fill synthesized word timings into lines that have none,
    /// when the lyric as a whole is word-timed (at least one
    /// line carries words). The line's span is its explicit end,
    /// else the next line's start, capped by a per-character
    /// estimate so a line before a long interlude does not
    /// stretch its sweep across the gap. Credit / empty /
    /// symbol-only lines stay plain. A wholly plain lyric is
    /// returned untouched — synthesis never invents a
    /// word-timed lyric out of LRC.
    public static func fillingWordTimings(_ lines: [LyricLine]) -> [LyricLine] {
        // Jack 2026-12-21: 逐字又回退整句。Two fallbacks caused
        // it: a wholly plain synced lyric (mirror/cache race)
        // got no synthesis at all, and any sung line containing
        // " - " or an early colon read as a credit and stayed
        // plain. Synced lines now always carry word timings;
        // credits are already stripped at parse time. A single
        // whole-line "word" is re-split too.
        return lines.enumerated().map { index, line in
            let wholeLineWord = line.words.count == 1
                && line.words[0].text.count >= line.text.count - 1
                && line.text.count > 4
            let distinctStarts = Set(line.words.map { Int(($0.time * 1000).rounded()) }).count
            let covered = line.words.map(\.text).joined().filter { !$0.isWhitespace }.count
            let needed = line.text.filter { !$0.isWhitespace }.count
            let degenerate = line.words.count > 1 && needed > 4
                && (distinctStarts < 2 || covered * 2 < needed)
            guard line.words.isEmpty || wholeLineWord || degenerate,
                  !line.text.isEmpty else { return line }
            let characters = Double(line.text.count)
            let estimate = min(max(characters * 0.4, 1.2), 9)
            var end = line.time + estimate
            if let explicit = line.endTime, explicit > line.time {
                end = min(explicit, line.time + max(estimate, explicit - line.time))
            } else if index + 1 < lines.count, lines[index + 1].time > line.time {
                end = line.time + min(lines[index + 1].time - line.time, estimate + 0.8)
            }
            let words = synthesizedWords(text: line.text, start: line.time, end: end)
            guard !words.isEmpty else { return line }
            var filled = line
            filled.words = words
            if filled.endTime == nil { filled.endTime = end }
            return filled
        }
    }

    /// Split `text` into sung tokens (each CJK character, each
    /// run of letters/digits, punctuation attached to the token
    /// before it) and spread them over `[start, end]`
    /// proportionally to token length.
    static func synthesizedWords(text: String, start: Double, end: Double) -> [LyricWord] {
        var tokens: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty { tokens.append(current); current = "" }
        }
        for character in text {
            if character.isWhitespace {
                current.append(character)
                flush()
            } else if character.unicodeScalars.allSatisfy({ $0.value < 0x2E80 }) && (character.isLetter || character.isNumber) {
                current.append(character)
            } else if character.isLetter || character.isNumber {
                flush()
                tokens.append(String(character))
            } else if tokens.isEmpty && current.isEmpty {
                current.append(character)
            } else {
                current.append(character)
                flush()
            }
        }
        flush()
        let sung = tokens.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !sung.isEmpty, end > start else { return [] }
        let weights = sung.map { Double(max($0.trimmingCharacters(in: .whitespaces).count, 1)) }
        let total = weights.reduce(0, +)
        var cursor = start
        return zip(sung, weights).map { token, weight in
            let span = (end - start) * weight / total
            defer { cursor += span }
            return LyricWord(time: cursor, endTime: cursor + span,
                             text: token)
        }
    }

    /// Parse NetEase YRC into lines with word timings (Yingxia
    /// `MusicLyrics.parseYRC`, `MusicTimedLyrics.swift:29-77`).
    /// A line is `[startMs,durationMs]` followed by
    /// `(beginMs,lengthMs,0)` word segments. Per-line tolerant
    /// (Jack 2026-12-20): a malformed line is salvaged as a
    /// plain timed line, never failing the whole parse into
    /// the LRC fallback; nil only when nothing readable
    /// remains.
    /// Credit lines come untimed as `[0,0](0,0,0) 作词 : …` and
    /// are skipped (duration 0). Punctuation carries zero-length
    /// intervals and attaches to the following sung word.
    public static func parseYRC(_ text: String) -> [LyricLine]? {
        guard text.utf8.count <= 1_048_576 else { return nil }
        let linePattern = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\]"#)
        let wordPattern = try? NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)"#)
        guard let linePattern, let wordPattern else { return nil }
        var result: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let row = raw.trimmingCharacters(in: .whitespaces)
            guard row.hasPrefix("[") else { continue } // YRC also includes JSON credit records.
            let ns = row as NSString
            // Jack 2026-12-20: one malformed line used to fail
            // the whole parse and the caller fell back to plain
            // LRC, losing every word timing in the song. Bad
            // lines are now salvaged as plain timed lines (or
            // skipped when nothing readable remains); the rest
            // of the song keeps its word timings.
            guard let header = linePattern.firstMatch(in: row, range: NSRange(location: 0, length: ns.length)),
                  let start = Double(ns.substring(with: header.range(at: 1))),
                  let duration = Double(ns.substring(with: header.range(at: 2))),
                  start.isFinite, duration.isFinite, (start + duration).isFinite else { continue }
            if duration == 0 { continue }
            let range = NSRange(location: header.range.length, length: ns.length - header.range.length)
            let matches = wordPattern.matches(in: row, range: range)
            func salvagedLine() -> LyricLine? {
                // Strip word tags from the body only: replacing
                // in the whole row would keep the `[start,dur]`
                // header in the salvaged text.
                let body = ns.substring(from: range.location)
                let plain = wordPattern.stringByReplacingMatches(
                    in: body, range: NSRange(location: 0, length: (body as NSString).length),
                    withTemplate: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !plain.isEmpty else { return nil }
                return LyricLine(time: start / 1000, text: plain,
                                 endTime: (start + duration) / 1000)
            }
            guard let first = matches.first, first.range.location == range.location else {
                if let salvaged = salvagedLine() { result.append(salvaged) }
                continue
            }
            var words: [LyricWord] = []
            var punctuation = ""
            for (index, match) in matches.enumerated() {
                let textStart = NSMaxRange(match.range)
                let textEnd = index + 1 < matches.count ? matches[index + 1].range.location : ns.length
                let token = ns.substring(with: NSRange(location: textStart, length: textEnd - textStart))
                guard let rawBegin = Double(ns.substring(with: match.range(at: 1))),
                      let rawLength = Double(ns.substring(with: match.range(at: 2))),
                      rawBegin.isFinite, rawLength.isFinite else {
                    // Unreadable timing: keep the token as text
                    // attached to the previous word.
                    if words.isEmpty { punctuation += token }
                    else { words[words.count - 1].text += token }
                    continue
                }
                if rawLength == 0 { punctuation += token; continue }
                // Clamp out-of-line / out-of-order timings into
                // the line instead of failing it.
                let begin = min(max(rawBegin, start), start + duration)
                let length = min(rawLength, start + duration - begin)
                let time = max(begin / 1000, words.last?.time ?? 0)
                words.append(LyricWord(time: time,
                                       endTime: max((begin + length) / 1000, time),
                                       text: punctuation + token))
                punctuation = ""
            }
            guard !words.isEmpty else {
                if let salvaged = salvagedLine() { result.append(salvaged) }
                continue
            }
            words[words.count - 1].text += punctuation
            words[0].text = words[0].text.replacingOccurrences(of: #"^\s+"#, with: "", options: .regularExpression)
            words[words.count - 1].text = words[words.count - 1].text.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
            words.removeAll { $0.text.isEmpty }
            let line = words.map(\.text).joined()
            guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            result.append(LyricLine(time: start / 1000, text: line, endTime: (start + duration) / 1000, words: words))
        }
        guard !result.isEmpty else { return nil }
        return result.enumerated().sorted {
            $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time
        }.map(\.element)
    }

    /// `[mm:ss.xx]` / `[mm:ss]` → seconds, or nil.
    public static func timeTag(_ tag: String) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let minutes = Double(parts[0]) else { return nil }
        // The seconds part may carry a fractional ".xx" / ",xx".
        let secondsText = parts[1].replacingOccurrences(of: ",", with: ".")
        guard let seconds = Double(secondsText) else { return nil }
        return minutes * 60 + seconds
    }

    /// Split enhanced-LRC word tags out of a line's text:
    /// `<00:12.34>word` marks a word's start. Returns the plain
    /// text and the word timings (relative to `base`, the line's
    /// own start, when a word tag has no explicit time of its own
    /// — word tags always carry one, so `base` is only a fallback).
    static func parseWords(_ text: String, base: Double) -> (String, [LyricWord]) {
        guard text.contains("<") else { return (text, []) }
        var plain = ""
        var words: [LyricWord] = []
        var index = text.startIndex
        var pendingTime: Double?
        while index < text.endIndex {
            if text[index] == "<",
               let close = text[index...].firstIndex(of: ">") {
                let tag = String(text[text.index(after: index)..<close])
                if let seconds = timeTag(tag) {
                    pendingTime = seconds
                }
                index = text.index(after: close)
            } else {
                let next = text[index...].firstIndex(of: "<") ?? text.endIndex
                let word = String(text[index..<next])
                if !word.isEmpty {
                    plain += word
                    words.append(LyricWord(time: pendingTime ?? base, text: word))
                    pendingTime = nil
                }
                index = next
            }
        }
        return (plain.trimmingCharacters(in: .whitespaces), words)
    }

    // MARK: TTML parsing (Yingxia `MusicTimedLyrics`, adapted)

    /// Parse TTML text (AMLL TTML DB) into timed lines. Each `<p>`
    /// becomes one line: its `begin` (or its first timed span's
    /// begin) is the line time; each `<span begin/dur>` (or
    /// `begin/end`) inside it becomes a word timing; `<br/>`
    /// becomes a newline inside the line's text. Translations
    /// are captured, never sung: an inline
    /// `<span ttm:role="x-translation">` direct child of the
    /// `<p>`, else a head `<translation><text for="key">` track
    /// matched by the `<p>`'s `itunes:key`, with Coda's language
    /// priority (`TTMLLyricParser.swift:123-181,330-340` in
    /// Wow-CaiCai/Coda). Times accept the
    /// TTML clock forms (`SS.s`, `MM:SS.ms`, `HH:MM:SS.ms`) and
    /// the suffixed forms (`500ms`, `12.5s`, `1m`, `1h`).
    /// Untimed paragraphs keep time 0. Partly untimed
    /// paragraphs keep their timed words and spread the rest
    /// over the gap (Jack 2026-12-20).
    /// Documents with a DOCTYPE/ENTITY declaration are rejected
    /// outright (XXE safety, as in Yingxia). Pure, covered by tests.
    public static func parseTTML(_ text: String) -> [LyricLine] {
        parseTTMLDetailed(text).map { $0.line }
    }

    /// The detailed form: each line plus whether it is timed (its
    /// `<p>` has a `begin`, or it has at least one timed word).
    /// The TTML fetcher requires every line timed and at least one
    /// line with words before it accepts a document.
    static func parseTTMLDetailed(_ text: String) -> [(line: LyricLine, timed: Bool)] {
        guard text.utf8.count <= 1_048_576,
              !text.localizedCaseInsensitiveContains("<!DOCTYPE"),
              !text.localizedCaseInsensitiveContains("<!ENTITY") else { return [] }
        // Finished paragraphs wait here until the whole document
        // is read: a head translation track is matched by key
        // only at the end, so its position in the document does
        // not matter (Coda parses the tracks before the lines,
        // `TTMLLyricParser.swift:123-135`).
        var pending: [(line: LyricLine, timed: Bool, key: String?,
                       inline: [TTMLTranslationCandidate])] = []
        var headTranslations: [String: [TTMLTranslationCandidate]] = [:]
        var stack: [TTMLFrame] = []
        var paragraph: TTMLParagraph?
        var index = text.startIndex
        var sawRootClose = false
        var malformed = false

        /// A text fragment's word time comes from its innermost
        /// timed `<span>` only — never from the enclosing `<p>`:
        /// a `<p begin>` times the line, not its words (Yingxia
        /// passes span times down, paragraph times stay at the
        /// line level). A fragment with no timed span ancestor is
        /// untimed text.
        func effectiveBegin() -> Double? {
            for frame in stack.reversed() where frame.name == "span" {
                if let begin = frame.begin { return begin }
            }
            return nil
        }

        func effectiveEnd() -> Double? {
            for frame in stack.reversed() where frame.name == "span" {
                if frame.begin != nil { return frame.end }
            }
            return nil
        }

        func suppressed() -> Bool {
            stack.contains { $0.suppressText }
        }

        /// The stack frame capturing translation text at the
        /// current position, if any: a head
        /// `<translation><text for="key">` (Coda
        /// `parseAuxiliaryTracks`, `TTMLLyricParser.swift:236-252`)
        /// or an inline `x-translation` span that is a direct
        /// child of the `<p>` (Coda `preferredRoleText`,
        /// `:313-320` — a translation nested in an `x-bg`
        /// background span belongs to that vocal, not the line,
        /// and Aloha has no background-vocal model to keep it in).
        func captureIndex() -> Int? {
            for frameIndex in stack.indices.reversed() {
                let frame = stack[frameIndex]
                if frame.name == "text", frame.forKey != nil,
                   stack[..<frameIndex].contains(where: { $0.name == "translation" }) {
                    return frameIndex
                }
                if frame.name == "span", frame.role == "x-translation",
                   frameIndex > 0, stack[frameIndex - 1].name == "p" {
                    return frameIndex
                }
            }
            return nil
        }

        func handleText(_ raw: String) {
            if let capture = captureIndex() {
                stack[capture].capturedText += decodeEntities(raw)
                return
            }
            guard paragraph != nil, !suppressed() else { return }
            let decoded = decodeEntities(raw)
            if decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if decoded.contains("\n") { return } // Indentation between tags.
                paragraph?.appendFragment(" ", begin: effectiveBegin(), end: effectiveEnd())
                return
            }
            let collapsed = decoded.replacingOccurrences(of: "[\\t\\r\\n ]+", with: " ", options: .regularExpression)
            paragraph?.appendFragment(collapsed, begin: effectiveBegin(), end: effectiveEnd())
        }

        while index < text.endIndex {
            if text[index] == "<" {
                guard let after = text.index(index, offsetBy: 1, limitedBy: text.endIndex), after < text.endIndex else { malformed = true; break }
                if text[after] == "!" {
                    if text[index...].hasPrefix("<!--") {
                        if let end = text[index...].range(of: "-->") {
                            index = end.upperBound
                            continue
                        }
                        malformed = true
                        break
                    }
                    malformed = true
                    break // Any other <!...>: not a lyric document.
                }
                if text[after] == "?" {
                    if let end = text[index...].range(of: "?>") {
                        index = end.upperBound
                        continue
                    }
                    malformed = true
                    break
                }
                guard let close = text[index...].firstIndex(of: ">") else { malformed = true; break }
                let inner = String(text[text.index(after: index)..<close])
                index = text.index(after: close)
                if inner.hasPrefix("/") {
                    let name = localName(String(inner.dropFirst()).trimmingCharacters(in: .whitespaces))
                    if name == "tt" { sawRootClose = true }
                    // A closing capture frame hands its text over:
                    // inline to the open paragraph, head tracks to
                    // the by-key table (language inherited from
                    // the `<translation>` container when the
                    // `<text>` carries none — Coda `:243-249`).
                    if stack.last?.name == name, let frame = stack.last {
                        let ancestors = Array(stack.dropLast())
                        if frame.name == "text", let key = frame.forKey,
                           let container = ancestors.last(where: { $0.name == "translation" }) {
                            headTranslations[key, default: []].append(
                                TTMLTranslationCandidate(
                                    language: frame.lang ?? container.lang,
                                    text: frame.capturedText))
                        } else if frame.name == "span", frame.role == "x-translation",
                                  ancestors.last?.name == "p" {
                            paragraph?.inlineTranslations.append(
                                TTMLTranslationCandidate(
                                    language: frame.lang, text: frame.capturedText))
                        }
                    }
                    if name == "p", let done = paragraph?.finish() {
                        pending.append(done)
                        paragraph = nil
                    }
                    if stack.last?.name == name { stack.removeLast() }
                    continue
                }
                var body = inner
                let selfClosing = body.hasSuffix("/")
                if selfClosing { body = String(body.dropLast()) }
                let token = body.prefix(while: { !$0.isWhitespace }).description
                let name = localName(token)
                let attributes = parseTTMLAttributes(String(body.dropFirst(token.count)))
                if name == "br" {
                    // A break inside a translation/romanization
                    // span is not sung text (Coda excludes those
                    // roles from the line text, `:155`).
                    if captureIndex() == nil, !suppressed() {
                        paragraph?.appendFragment("\n", begin: effectiveBegin(), end: effectiveEnd())
                    }
                    continue
                }
                let begin = attributes["begin"].flatMap(ttmlSeconds)
                var end = attributes["end"].flatMap(ttmlSeconds)
                if end == nil, let begin, let duration = attributes["dur"].flatMap(ttmlSeconds) {
                    end = begin + duration
                }
                let role = attributes["role"] ?? ""
                let suppress = name == "head" || name == "metadata"
                    || name == "translation" || name == "transliteration"
                    || role == "x-translation" || role == "x-roman" || role == "x-romanization"
                if name == "p", paragraph == nil {
                    paragraph = TTMLParagraph(begin: begin, end: end, key: attributes["key"])
                }
                if !selfClosing {
                    stack.append(TTMLFrame(
                        name: name, begin: begin, end: end, suppressText: suppress,
                        role: role, lang: attributes["lang"], forKey: attributes["for"]))
                }
            } else {
                let next = text[index...].firstIndex(of: "<") ?? text.endIndex
                handleText(String(text[index..<next]))
                index = next
            }
        }
        // A document cut off mid-tag, or never closed at the
        // root, is rejected whole (Yingxia's XMLParser fails the
        // same way) — a truncated download must not surface as a
        // half lyric.
        guard !malformed, sawRootClose else { return [] }
        if let done = paragraph?.finish() {
            pending.append(done)
        }
        // Inline translation first, else the head track for the
        // line's key (Coda `:160-162`).
        let lines = pending.map { entry -> (line: LyricLine, timed: Bool) in
            var line = entry.line
            let translation = preferredTTMLTranslation(entry.inline)
                ?? entry.key.flatMap { preferredTTMLTranslation(headTranslations[$0] ?? []) }
            if let translation { line.translation = translation }
            return (line, entry.timed)
        }
        return lines.sorted { $0.line.time < $1.line.time }
    }

    /// The preferred translation among candidates: non-empty
    /// after trimming, best language first (Coda
    /// `preferredTrack` + `languagePriority`,
    /// `TTMLLyricParser.swift:322-340`: zh-Hans, then other
    /// zh, then en, then anything else; document order breaks
    /// ties). Internal whitespace runs collapse to one space,
    /// as in the sung text.
    private static func preferredTTMLTranslation(_ candidates: [TTMLTranslationCandidate]) -> String? {
        let usable = candidates.compactMap { candidate -> (priority: Int, text: String)? in
            let text = candidate.text
                .replacingOccurrences(of: "[\\t\\r\\n ]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return (ttmlLanguagePriority(candidate.language), text)
        }
        return usable.min { $0.priority < $1.priority }?.text
    }

    /// Coda `languagePriority` (`TTMLLyricParser.swift:330-340`),
    /// verbatim.
    private static func ttmlLanguagePriority(_ language: String?) -> Int {
        let value = language?.lowercased() ?? ""
        if value.contains("zh-hans") || value.contains("zh_cn") || value == "zh-cn" { return 0 }
        if value == "zh" || value.hasPrefix("zh-") { return 1 }
        if value.hasPrefix("en") { return 2 }
        return 3
    }

    /// A TTML time expression → seconds, or nil. Mirrors Yingxia's
    /// `MusicTTMLNode.seconds`: `HH:MM:SS.ms` / `MM:SS.ms`
    /// (minutes/seconds < 60, hours whole), or a plain number of
    /// seconds, or a suffixed `ms` / `h` / `m` / `s` value
    /// (`ms` is checked first — `500ms` ends in `s` too).
    public static func ttmlSeconds(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2 || parts.count == 3 {
            let values = parts.compactMap { Double($0) }
            guard values.count == parts.count,
                  values.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  values.dropFirst().allSatisfy({ $0 < 60 }),
                  values.dropLast().allSatisfy({ $0.rounded() == $0 }) else { return nil }
            return values.reduce(0) { $0 * 60 + $1 }
        }
        for (unit, multiplier) in [("ms", 0.001), ("h", 3600.0), ("m", 60.0), ("s", 1.0)] where text.hasSuffix(unit) {
            guard let value = Double(text.dropLast(unit.count)), value.isFinite, value >= 0 else { return nil }
            return value * multiplier
        }
        guard let value = Double(text), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// Strip a namespace prefix (`tt:p` → `p`).
    static func localName(_ raw: String) -> String {
        raw.split(separator: ":").last.map(String.init) ?? raw
    }

    /// Parse `name="value"` / `name='value'` pairs out of a tag's
    /// remainder. Attribute names are namespace-stripped; values
    /// are entity-decoded.
    static func parseTTMLAttributes(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = raw.startIndex
        while index < raw.endIndex {
            while index < raw.endIndex, raw[index].isWhitespace { index = raw.index(after: index) }
            guard index < raw.endIndex else { break }
            let nameStart = index
            while index < raw.endIndex, raw[index] != "=", raw[index] != "/" , !raw[index].isWhitespace {
                index = raw.index(after: index)
            }
            let name = String(raw[nameStart..<index])
            guard !name.isEmpty else { break }
            while index < raw.endIndex, raw[index].isWhitespace { index = raw.index(after: index) }
            guard index < raw.endIndex, raw[index] == "=" else { continue }
            index = raw.index(after: index)
            while index < raw.endIndex, raw[index].isWhitespace { index = raw.index(after: index) }
            guard index < raw.endIndex, raw[index] == "\"" || raw[index] == "'" else { continue }
            let quote = raw[index]
            index = raw.index(after: index)
            let valueStart = index
            while index < raw.endIndex, raw[index] != quote { index = raw.index(after: index) }
            let value = String(raw[valueStart..<index])
            if index < raw.endIndex { index = raw.index(after: index) }
            result[localName(name)] = decodeEntities(value)
        }
        return result
    }

    /// Decode XML entities (`&amp;` etc., plus `&#NN;` / `&#xHH;`).
    /// Unknown entities are left as-is.
    static func decodeEntities(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var out = ""
        var index = raw.startIndex
        while index < raw.endIndex {
            if raw[index] == "&" {
                let limit = raw.index(index, offsetBy: 10, limitedBy: raw.endIndex) ?? raw.endIndex
                if let semi = raw[index...].firstIndex(of: ";"), semi <= limit {
                    let entity = String(raw[raw.index(after: index)..<semi])
                    switch entity {
                    case "amp": out += "&"
                    case "lt": out += "<"
                    case "gt": out += ">"
                    case "quot": out += "\""
                    case "apos": out += "'"
                    default:
                        if entity.hasPrefix("#x") || entity.hasPrefix("#X"),
                           let code = UInt32(entity.dropFirst(2), radix: 16),
                           let scalar = UnicodeScalar(code) {
                            out.append(Character(scalar))
                        } else if entity.hasPrefix("#"),
                                  let code = UInt32(entity.dropFirst()),
                                  let scalar = UnicodeScalar(code) {
                            out.append(Character(scalar))
                        } else {
                            out += "&" + entity + ";"
                        }
                    }
                    index = raw.index(after: semi)
                    continue
                }
            }
            out.append(raw[index])
            index = raw.index(after: index)
        }
        return out
    }
}

// MARK: - TTML scanner state (private to this file)

/// One translation text with its language, awaiting the
/// language-priority pick (Coda `AuxiliaryTrack`,
/// `TTMLLyricParser.swift:370-374`, minus syllables — Aloha's
/// line model keeps translation as plain text).
private struct TTMLTranslationCandidate {
    var language: String?
    var text: String
}

/// One open TTML element on the scanner's stack.
private struct TTMLFrame {
    var name: String
    var begin: Double?
    var end: Double?
    /// True for `<head>` / `<metadata>` and for translation /
    /// romanization spans: their text is never sung text.
    var suppressText: Bool
    /// `ttm:role`, namespace-stripped ("" when absent).
    var role: String = ""
    /// `xml:lang`, namespace-stripped.
    var lang: String?
    /// A head `<text for="key">`'s line key.
    var forKey: String?
    /// Translation text captured inside this frame.
    var capturedText = ""
}

/// One `<p>` being accumulated: its text, its word timings, and
/// whether any sung text in it had no timing.
private struct TTMLParagraph {
    var text = ""
    /// Sung fragments in order, each with its span timing when
    /// it had one. Jack 2026-12-20: a partly untimed paragraph
    /// used to lose ALL its word timings; timed fragments now
    /// keep theirs and untimed ones are spread over the gap
    /// between their timed neighbours in `finish()`.
    var fragments: [(text: String, begin: Double?, end: Double?)] = []
    var begin: Double?
    var end: Double?
    /// `itunes:key`, matched against head translation tracks.
    var key: String?
    /// Inline `x-translation` spans, in document order.
    var inlineTranslations: [TTMLTranslationCandidate] = []

    mutating func appendFragment(_ fragment: String, begin: Double?, end: Double?) {
        text += fragment
        guard !fragment.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        fragments.append((fragment, begin, end))
    }

    func finish() -> (line: LyricLine, timed: Bool, key: String?,
                      inline: [TTMLTranslationCandidate])? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var words: [LyricWord] = []
        if fragments.contains(where: { $0.begin != nil }) {
            for (index, fragment) in fragments.enumerated() {
                if let begin = fragment.begin {
                    let fragmentText = fragment.text.trimmingCharacters(in: .whitespaces)
                    guard !fragmentText.isEmpty else { continue }
                    if let last = words.last, last.time == begin {
                        words[words.count - 1].text += fragmentText
                    } else {
                        words.append(LyricWord(
                            time: begin,
                            endTime: fragment.end.flatMap { $0 > begin ? $0 : nil },
                            text: fragmentText))
                    }
                } else {
                    // Untimed text between timed neighbours:
                    // spread its tokens over the gap.
                    let anchorStart = words.last?.endTime ?? words.last?.time
                        ?? begin ?? fragments[index...].compactMap(\.begin).first ?? 0
                    let nextBegin = fragments[(index + 1)...].compactMap(\.begin).first
                    var anchorEnd = nextBegin ?? end ?? anchorStart
                    if anchorEnd <= anchorStart {
                        anchorEnd = anchorStart
                            + Double(max(fragment.text.count, 1)) * 0.35
                    }
                    words += LyricParser.synthesizedWords(
                        text: fragment.text, start: anchorStart, end: anchorEnd)
                }
            }
            words.removeAll { $0.text.isEmpty }
        }
        let time = begin ?? words.first?.time ?? 0
        let timed = begin != nil || !words.isEmpty
        let lineEnd = end ?? words.last?.endTime
        return (LyricLine(time: time, text: trimmed, endTime: lineEnd, words: words),
                timed, key, inlineTranslations)
    }
}

// MARK: - Online lyric fetchers

/// One platform's public lyric endpoint. The three fetchers below
/// are the only network code in this file; everything else is pure
/// parsing. A fetcher throws `.noResource` when the service has no
/// lyric for the song (empty lyric, missing field, non-zero code)
/// — the loader then tries the next platform ID.
public enum OnlineLyrics {
    /// QQ: `c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg`,
    /// `lyric` field is LRC text. Verified live 2026-12-07
    /// (mid 0039MnYb0qxYhV, 68 lines).
    public static func qq(songID: String, session: URLSession) async throws -> Lyrics {
        var components = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")!
        components.queryItems = [
            URLQueryItem(name: "songmid", value: songID),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1"),
            URLQueryItem(name: "g_tk", value: "5381"),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 8)
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root.jsonInt("code") == 0,
              let text = root.jsonString("lyric") else {
            throw SourceError.noResource
        }
        let (lines, synced) = LyricParser.parseLRCWithSync(text)
        guard !lines.isEmpty else { throw SourceError.noResource }
        // QQ's `trans` is the translation lyric, matched onto the
        // lines by nearest time (Yingxia `MusicLyrics.parse`).
        let translated: [LyricLine]
        if let trans = root.jsonString("trans"), !trans.isEmpty {
            translated = LyricParser.addingTranslation(lines, translation: trans)
        } else {
            translated = lines
        }
        return Lyrics(lines: translated, sourceLabel: "QQ", synced: synced)
    }

    /// NetEase: `music.163.com/api/song/lyric`, `lrc.lyric` is
    /// LRC text; `yrc.lyric` (when present) is the word-timed
    /// variant and wins — parsed by its own YRC parser
    /// (Yingxia `MusicLyrics.parseYRC`), never by the LRC
    /// parser: YRC lines (`[12345,6789](0,123,0)word…`) carry
    /// no `[mm:ss]` stamps, so the LRC parser found nothing in
    /// them and every NetEase word-timed lyric came back empty.
    /// A malformed YRC falls back to the LRC text. Verified live
    /// 2026-12-07 (id 2668397359, 65 lines).
    public static func netease(songID: String, session: URLSession) async throws -> Lyrics {
        var components = URLComponents(string: "https://music.163.com/api/song/lyric")!
        components.queryItems = [
            URLQueryItem(name: "id", value: songID),
            URLQueryItem(name: "lv", value: "-1"),
            URLQueryItem(name: "kv", value: "-1"),
            URLQueryItem(name: "tv", value: "-1"),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 8)
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError.noResource
        }
        let yrc = root.jsonDict("yrc")?.jsonString("lyric") ?? ""
        let lrc = root.jsonDict("lrc")?.jsonString("lyric") ?? ""
        var lines: [LyricLine]
        var synced = true
        if !yrc.isEmpty, let yrcLines = LyricParser.parseYRC(yrc) {
            lines = yrcLines
        } else {
            let parsed = LyricParser.parseLRCWithSync(lrc)
            lines = parsed.lines
            synced = parsed.synced
        }
        guard !lines.isEmpty else { throw SourceError.noResource }
        // NetEase's `tlyric` is the translation lyric, matched
        // onto the lines by nearest time (Yingxia
        // `MusicLyrics.parse`).
        if let tlyric = root.jsonDict("tlyric")?.jsonString("lyric"), !tlyric.isEmpty {
            lines = LyricParser.addingTranslation(lines, translation: tlyric)
        }
        return Lyrics(lines: lines, sourceLabel: "NetEase", synced: synced)
    }

    /// Kuwo: `m.kuwo.cn/newh5/singles/songinfoandlrc`, `data.lrclist`
    /// is `[{lineLyric, time}]` with `time` in seconds as a string.
    /// Shape per the public LX Music Kuwo source; NOT verified from
    /// this VM (the endpoint answers status 301 from datacenter IPs
    /// on 2026-12-07), so a failure here is expected on some
    /// networks and the loader moves on.
    public static func kuwo(songID: String, session: URLSession) async throws -> Lyrics {
        let bare = songID.replacingOccurrences(of: "MUSIC_", with: "")
        var components = URLComponents(string: "http://m.kuwo.cn/newh5/singles/songinfoandlrc")!
        components.queryItems = [URLQueryItem(name: "musicId", value: bare)]
        var request = URLRequest(url: components.url!, timeoutInterval: 8)
        request.setValue("https://www.kuwo.cn/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root.jsonInt("status") == 200 else {
            throw SourceError.noResource
        }
        let list = root.jsonDict("data")?.jsonArray("lrclist") ?? []
        var lines: [LyricLine] = []
        for entry in list {
            guard let text = entry.jsonString("lineLyric"),
                  !text.trimmingCharacters(in: .whitespaces).isEmpty,
                  let time = entry.jsonDouble("time") ?? Double(entry.jsonString("time") ?? "") else { continue }
            lines.append(LyricLine(time: time, text: text))
        }
        guard !lines.isEmpty else { throw SourceError.noResource }
        return Lyrics(lines: lines.sorted { $0.time < $1.time }, sourceLabel: "Kuwo")
    }

    /// Fetch by platform, for a track's song ID on that platform.
    public static func fetch(platform: MusicPlatform, songID: String, session: URLSession) async throws -> Lyrics {
        switch platform {
        case .qq: return try await qq(songID: songID, session: session)
        case .netease: return try await netease(songID: songID, session: session)
        case .kuwo: return try await kuwo(songID: songID, session: session)
        case .migu, .ext, .server, .local: throw SourceError.noResource
        }
    }
}

// MARK: - Online TTML lyrics (Yingxia `MusicOnlineTTML`, adapted)
//
// Word-timed lyrics from AMLL TTML DB
// (https://github.com/amll-dev/amll-ttml-db). Template source:
// Yingxia's `MusicOnlineTTML.swift` (read from upstream
// 2026-12-07) + `App/MusicOnlineLyricsSettings.swift`:
//   - Official service: `https://api.amll.dev/v1/lyrics`.
//     ID lookup is `GET /get?ncmMusicId=<id>` (NetEase) or
//     `GET /get?qqMusicId=<id>` (QQ); the answer is a JSON
//     envelope `{status, data: {lyrics: "<ttml…>"}}`. Title
//     search is `GET /search?musicName=<title>&pageSize=50`
//     (official service only, never a mirror — a mirror must
//     not silently receive metadata it was not given).
//   - Mirror: an HTTPS template containing `%s` for the song ID
//     and optional `%p` for `ncm-lyrics` / `qq-lyrics`.
//     A mirror answers raw TTML (no JSON envelope) and is only
//     ever asked by song ID.
//   - Order: QQ first when the track's own platform is QQ, else
//     NetEase first (Yingxia's rule); only QQ/NetEase IDs are
//     tried — AMLL knows no other platform's IDs.
//   - A document only counts when every line is timed and at
//     least one line has word timings (Yingxia's gate); anything
//     else is "missing" and the loader falls back to LRC.
//   - `enabled` is the settings switch (`onlineTTMLLyrics`):
//     when off, nothing is fetched and no ID/title is sent.
//
// Deviations from Yingxia, noted honestly: Yingxia's title search
// also requires the album to match; this plugin's tracks often
// carry no album, so the album check applies only when the track
// has one. The in-memory cache (128 entries / 8 MB) is not
// reproduced — the loader's caller can re-request, and a miss is
// cheap. The QQ-MID → numeric-ID resolution step is not
// reproduced: this plugin's QQ IDs are already the IDs the
// catalogs return.

public struct TTMLLyricsSource: Sendable {
    /// The official AMLL service base (no trailing slash).
    public static let officialServiceBase = "https://api.amll.dev/v1/lyrics"
    private static let jsonLimit = 2 * 1_024 * 1_024
    private static let ttmlLimit = 1 * 1_024 * 1_024
    private static let timeout: TimeInterval = 8

    /// The settings switch. Off = never fetch.
    public let enabled: Bool
    /// The mirror template (`%s` / `%p`), or nil for the official
    /// service. An empty/whitespace-only value is treated as nil.
    public let mirrorTemplate: String?
    public let session: URLSession

    public init(enabled: Bool, mirrorTemplate: String? = nil, session: URLSession = .shared) {
        self.enabled = enabled
        if let template = mirrorTemplate?.trimmingCharacters(in: .whitespacesAndNewlines), !template.isEmpty {
            self.mirrorTemplate = template
        } else {
            self.mirrorTemplate = nil
        }
        self.session = session
    }

    /// The TTML lyric for a track, or nil on any failure (no
    /// network, no match, bad parse — the caller falls back to
    /// LRC). Never throws, never returns a partial lyric.
    public func lyrics(for track: PlaylistTrack) async -> Lyrics? {
        await lyricsWithMatch(for: track)?.lyrics
    }

    /// As `lyrics(for:)`, plus whether the record was found by
    /// the track's own catalog id (`matchedByID`, Coda
    /// `AMLLLyricsAPI.swift:37-61`: own id in the index is an
    /// id match, a title search hit is not — it must score by
    /// its metadata like any other search candidate, never
    /// claim the id-match 100).
    public func lyricsWithMatch(
        for track: PlaylistTrack
    ) async -> (lyrics: Lyrics, matchedByID: Bool)? {
        guard enabled else { return nil }
        if let template = mirrorTemplate {
            guard Self.isValidMirrorTemplate(template) else { return nil }
            for (platform, songID) in Self.orderedIDs(for: track) {
                guard let url = Self.mirrorURL(songID: songID, platform: platform, template: template) else { continue }
                switch await fetchTTML(url: url) {
                case .found(let lyrics): return (lyrics, true)
                case .missing: continue
                case .unavailable: return nil
                }
            }
            return nil
        }
        for (platform, songID) in Self.orderedIDs(for: track) {
            let url = Self.officialGetURL(songID: songID, platform: platform)
            switch await fetchEnvelope(url: url) {
            case .found(let lyrics): return (lyrics, true)
            case .missing: continue
            case .unavailable: continue
            }
        }
        guard Self.canSearch(track) else { return nil }
        switch await search(track: track) {
        case .found(let lyrics): return (lyrics, false)
        case .missing, .unavailable: return nil
        }
    }

    // MARK: URL templates (pure)

    /// A mirror template is valid when empty (official service) or
    /// an HTTPS URL containing `%s`, ≤ 2048 bytes, with no user,
    /// password or fragment (Yingxia's rule, verbatim).
    public static func isValidMirrorTemplate(_ value: String) -> Bool {
        let template = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if template.isEmpty { return true }
        guard template.utf8.count <= 2_048, template.contains("%s") else { return false }
        let sample = template.replacingOccurrences(of: "%s", with: "123")
            .replacingOccurrences(of: "%p", with: "ncm-lyrics")
        guard sample.removingPercentEncoding != nil,
              let url = URLComponents(string: sample), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.fragment == nil, url.url != nil else { return false }
        return true
    }

    /// Fill a mirror template: `%s` is the song ID (encoded as one
    /// URL component, so a malformed catalog ID cannot smuggle in
    /// a `/` or `?`), `%p` is `ncm-lyrics` or `qq-lyrics`.
    public static func mirrorURL(songID: String, platform: MusicPlatform, template: String) -> URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let id = songID.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let filled = template.replacingOccurrences(of: "%s", with: id)
            .replacingOccurrences(of: "%p", with: platform == .netease ? "ncm-lyrics" : "qq-lyrics")
        return URL(string: filled)
    }

    /// Official ID lookup: `/get?ncmMusicId=` or `/get?qqMusicId=`.
    public static func officialGetURL(songID: String, platform: MusicPlatform) -> URL {
        var components = URLComponents(string: officialServiceBase + "/get")!
        components.queryItems = [
            URLQueryItem(name: platform == .netease ? "ncmMusicId" : "qqMusicId", value: songID),
        ]
        return components.url!
    }

    /// Official ID lookup by the AMLL record id: `/get?id=`.
    public static func officialGetByRecordID(_ recordID: String) -> URL {
        var components = URLComponents(string: officialServiceBase + "/get")!
        components.queryItems = [URLQueryItem(name: "id", value: recordID)]
        return components.url!
    }

    /// Official title search: `/search?musicName=&pageSize=50`.
    public static func officialSearchURL(title: String) -> URL {
        var components = URLComponents(string: officialServiceBase + "/search")!
        components.queryItems = [
            URLQueryItem(name: "musicName", value: title),
            URLQueryItem(name: "pageSize", value: "50"),
        ]
        return components.url!
    }

    /// The track's QQ/NetEase IDs in lookup order: QQ first when
    /// the track's own platform is QQ, else NetEase first.
    public static func orderedIDs(for track: PlaylistTrack) -> [(platform: MusicPlatform, songID: String)] {
        let order: [MusicPlatform] = track.source == .qq ? [.qq, .netease] : [.netease, .qq]
        var ids: [(platform: MusicPlatform, songID: String)] = []
        for platform in order {
            if let songID = track.songID(for: platform), !songID.isEmpty {
                ids.append((platform, songID))
            }
        }
        return ids
    }

    /// Whether a title search is possible: a title and an artist
    /// (both normalizing to something). The album check in
    /// `searchMatchID` applies only when the track has an album.
    public static func canSearch(_ track: PlaylistTrack) -> Bool {
        !MusicMatching.normalize(track.title).isEmpty
            && !(track.artist.map(MusicMatching.normalize) ?? "").isEmpty
    }

    // MARK: Envelope parsing (pure)

    private enum EnvelopeOutcome {
        case lyrics(String)
        case missing
        case unavailable
    }

    /// Parse the official service's JSON envelope
    /// `{status, data: {lyrics}}`: `status` 404/400 or an empty
    /// lyric is "missing"; any other non-200 status or unparsable
    /// JSON is "unavailable".
    private static func parseEnvelope(_ data: Data) -> EnvelopeOutcome {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .unavailable
        }
        let status = root.jsonInt("status")
        if status == 404 || status == 400 { return .missing }
        if let status, status != 200 { return .unavailable }
        guard let text = root.jsonDict("data")?.jsonString("lyrics"), !text.isEmpty else {
            return .missing
        }
        return .lyrics(text)
    }

    /// The TTML text inside an envelope, or nil (missing or
    /// unavailable alike — use `parseEnvelope` when the
    /// distinction matters).
    public static func envelopeLyrics(from data: Data) -> String? {
        if case .lyrics(let text) = parseEnvelope(data) { return text }
        return nil
    }

    /// Parse a TTML document into a lyric, applying Yingxia's
    /// acceptance gate: every line timed and at least one line
    /// with word timings. Returns nil for a document that fails
    /// the gate — the caller treats that as "no match".
    public static func lyricsFromTTML(_ text: String) -> Lyrics? {
        let detailed = LyricParser.parseTTMLDetailed(text)
        guard !detailed.isEmpty,
              detailed.allSatisfy({ $0.timed }),
              detailed.contains(where: { !$0.line.words.isEmpty }) else { return nil }
        return Lyrics(lines: detailed.map { $0.line }, sourceLabel: "AMLL TTML DB")
    }

    /// The AMLL record id matching a track in a `/search` answer,
    /// or nil. A match needs the normalized title to equal, the
    /// normalized artist to be among the record's artists, and —
    /// when the track names an album — the normalized album to be
    /// among the record's albums. The page must be complete
    /// (fewer than 50 items, or the pagination says there is no
    /// next page) and the matches must all share one record id;
    /// two different records fitting the same metadata need a
    /// catalog ID to disambiguate, which a title search has not
    /// got. Pure, covered by tests.
    public static func searchMatchID(from data: Data, track: PlaylistTrack) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root.jsonDict("data"),
              let items = payload.jsonArray("items") else { return nil }
        guard isCompletePage(items: items, pagination: payload.jsonDict("pagination")) else { return nil }
        let title = MusicMatching.normalize(track.title)
        let artist = track.artist.map(MusicMatching.normalize) ?? ""
        let album = track.album.map(MusicMatching.normalize) ?? ""
        var matched: Set<String> = []
        for item in items {
            guard let id = identifier(item["id"]), !id.isEmpty else { continue }
            let names = (item["musicNames"] as? [Any] ?? []).compactMap { $0 as? String }
            let artists = (item["artistNames"] as? [Any] ?? []).compactMap { $0 as? String }
            let albums = (item["albumNames"] as? [Any] ?? []).compactMap { $0 as? String }
            guard names.contains(where: { MusicMatching.normalize($0) == title }),
                  artists.contains(where: { MusicMatching.normalize($0) == artist }),
                  album.isEmpty || albums.contains(where: { MusicMatching.normalize($0) == album }) else { continue }
            matched.insert(id)
        }
        guard matched.count == 1, let id = matched.first else { return nil }
        return id
    }

    /// A search page is complete when it holds fewer than 50 items
    /// or its pagination says there is no next page (Yingxia's
    /// rule). An id that is a JSON number decodes to its digits.
    static func identifier(_ value: Any?) -> String? {
        switch value {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    private static func isCompletePage(items: [[String: Any]], pagination: [String: Any]?) -> Bool {
        guard items.count <= 50 else { return false }
        if let pagination {
            if pagination["hasMore"] as? Bool == true
                || pagination["hasNext"] as? Bool == true
                || pagination["hasNextPage"] as? Bool == true { return false }
            if let total = pagination.jsonInt("total"), total != items.count { return false }
            if let page = pagination.jsonInt("page"), page != 1 { return false }
            if let pages = pagination.jsonInt("totalPages"), pages > 1 { return false }
            if pagination["hasMore"] as? Bool == false
                || pagination["hasNext"] as? Bool == false
                || pagination["hasNextPage"] as? Bool == false
                || pagination.jsonInt("total") == items.count { return true }
        }
        return items.count < 50
    }

    // MARK: Fetching (private)

    private enum FetchResult {
        case found(Lyrics)
        case missing
        case unavailable
    }

    /// Fetch a mirror URL: raw TTML, no JSON envelope.
    private func fetchTTML(url: URL) async -> FetchResult {
        let request = URLRequest(url: url, timeoutInterval: Self.timeout)
        let data: Data
        let response: URLResponse
        do {
            let fetched = try await session.fetchData(for: request)
            data = fetched.0
            response = fetched.1
        } catch {
            return .unavailable
        }
        guard let http = response as? HTTPURLResponse else { return .unavailable }
        if http.statusCode == 404 || http.statusCode == 400 || http.statusCode == 204 { return .missing }
        guard (200..<300).contains(http.statusCode), data.count <= Self.ttmlLimit,
              let text = String(data: data, encoding: .utf8),
              let lyrics = Self.lyricsFromTTML(text) else { return .unavailable }
        return .found(lyrics)
    }

    /// Fetch an official `/get` URL: JSON envelope, then TTML.
    private func fetchEnvelope(url: URL) async -> FetchResult {
        let request = URLRequest(url: url, timeoutInterval: Self.timeout)
        let data: Data
        let response: URLResponse
        do {
            let fetched = try await session.fetchData(for: request)
            data = fetched.0
            response = fetched.1
        } catch {
            return .unavailable
        }
        guard let http = response as? HTTPURLResponse else { return .unavailable }
        if http.statusCode == 404 || http.statusCode == 400 || http.statusCode == 204 { return .missing }
        guard (200..<300).contains(http.statusCode), data.count <= Self.jsonLimit else { return .unavailable }
        switch Self.parseEnvelope(data) {
        case .lyrics(let text):
            guard let lyrics = Self.lyricsFromTTML(text) else { return .missing }
            return .found(lyrics)
        case .missing: return .missing
        case .unavailable: return .unavailable
        }
    }

    /// Official title search, then one `/get?id=` for the single
    /// matching record. Mirrors only ever get IDs, never this.
    private func search(track: PlaylistTrack) async -> FetchResult {
        let request = URLRequest(url: Self.officialSearchURL(title: track.title), timeoutInterval: Self.timeout)
        let data: Data
        let response: URLResponse
        do {
            let fetched = try await session.fetchData(for: request)
            data = fetched.0
            response = fetched.1
        } catch {
            return .unavailable
        }
        guard let http = response as? HTTPURLResponse else { return .unavailable }
        if http.statusCode == 404 { return .missing }
        guard (200..<300).contains(http.statusCode), data.count <= Self.jsonLimit else { return .unavailable }
        guard let recordID = Self.searchMatchID(from: data, track: track) else { return .missing }
        return await fetchEnvelope(url: Self.officialGetByRecordID(recordID))
    }

    /// The `/search` answer as a list of records (1.0.102, for
    /// the Choose-Lyrics picker — Yingxia
    /// `MusicTTMLSearchService.search`, called from
    /// `MusicLyricsPicker.ttmlCandidates`): every item on the
    /// page, in the service's order, with the names as the
    /// service lists them. Throws on a network failure or a
    /// non-2xx status so the picker can offer a retry; an empty
    /// or unparsable page is an empty list. Gated on `enabled`
    /// (Jack 2026-12-14): AMLL TTML is used only when the user
    /// enabled it in settings — the picker must not force it on.
    public func searchResults(query: String) async throws -> [MusicTTMLSearchResult] {
        guard enabled else { return [] }
        let request = URLRequest(url: Self.officialSearchURL(title: query), timeoutInterval: Self.timeout)
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= Self.jsonLimit,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root.jsonDict("data"),
              let items = payload.jsonArray("items") else {
            return []
        }
        return items.compactMap { item -> MusicTTMLSearchResult? in
            guard let id = Self.identifier(item["id"]), !id.isEmpty else { return nil }
            let names = (item["musicNames"] as? [Any] ?? []).compactMap { $0 as? String }
            let artists = (item["artistNames"] as? [Any] ?? []).compactMap { $0 as? String }
            let albums = (item["albumNames"] as? [Any] ?? []).compactMap { $0 as? String }
            guard let title = names.first, !title.isEmpty else { return nil }
            return MusicTTMLSearchResult(id: id, title: title, artists: artists, album: albums.first)
        }
    }

    /// The TTML lyric for one `/search` record (1.0.102, for the
    /// picker's TTML rows — Yingxia
    /// `MusicLyricsPicker.ttmlText`): one `/get?id=` fetch, nil
    /// when the record has no usable TTML. Gated on `enabled`,
    /// like `searchResults`.
    public func lyricsForRecord(id: String) async -> Lyrics? {
        guard enabled else { return nil }
        switch await fetchEnvelope(url: Self.officialGetByRecordID(id)) {
        case .found(let lyrics): return lyrics
        case .missing, .unavailable: return nil
        }
    }
}

// MARK: - Lyric loader

/// Loads a track's lyric: the user's mirrored (pasted/corrected)
/// lyric first, then the online TTML lyric when a TTML source is
/// configured (see `TTMLLyricsSource` — only when the user enabled
/// online TTML lyrics; any TTML failure silently falls through),
/// then the listener's own lyrics server when one is set and
/// switched on (1.0.102; timed lyrics only), then the online LRC
/// lyric for each platform ID the track carries, in platform
/// order, and finally a keyword-search fallback for tracks with
/// no usable platform IDs at all (YouTube / Spotify-matched /
/// sourced tracks whose IDs failed): search "title artist" on the
/// catalogs and take the lyric of the first result that is the
/// same recording — never a wrong song's lyric. Returns nil when
/// no source has one — a track without lyrics simply shows no
/// lyric panel, never an error.
public struct LyricsLoader {
    public let mirror: LyricsMirrorStore
    public let session: URLSession
    /// The TTML source, or nil when online TTML lyrics are off.
    /// The plugin layer builds it from settings
    /// (`onlineTTMLLyrics` + `ttmlMirrorURL`); a nil or
    /// disabled source never fetches AMLL TTML.
    public let ttml: TTMLLyricsSource?
    /// The listener's own lyrics server (1.0.102, Yingxia
    /// `MusicLyricsAPISource`, `Sources/TVCore/MusicLyrics.swift:340-352`):
    /// asked with the TTML source and ahead of the catalogs; only
    /// its timed lyrics replace the catalogs'. Nil when no server
    /// is set and switched on.
    public let api: MusicLyricsAPISource?
    /// Keyword-search catalogs for the ID-less fallback: plugin
    /// catalogs injected by the UI layer. Defaults to none — the
    /// host searches no platform itself.
    public let catalogs: [any MusicCatalogSource]
    /// Lyric fetch for a platform song ID: a plugin's
    /// `lyrics@1.getLyrics`, injected by the UI layer. Defaults
    /// to finding nothing (no plugin, no platform lyric).
    public let lyricFetch: @Sendable (MusicPlatform, String) async throws -> Lyrics

    public init(
        mirror: LyricsMirrorStore,
        session: URLSession = .shared,
        ttml: TTMLLyricsSource? = nil,
        api: MusicLyricsAPISource? = nil,
        catalogs: [any MusicCatalogSource]? = nil,
        lyricFetch: (@Sendable (MusicPlatform, String) async throws -> Lyrics)? = nil
    ) {
        self.mirror = mirror
        self.session = session
        self.ttml = ttml
        self.api = api
        self.catalogs = catalogs ?? []
        self.lyricFetch = lyricFetch ?? { _, _ in throw SourceError.noResource }
    }

    public func load(track: PlaylistTrack) async -> Lyrics? {
        if let mirrored = await mirror.lyrics(for: track) {
            return mirrored
        }
        if let ttml, let lyrics = await ttml.lyrics(for: track) {
            return lyrics
        }
        // (1.0.102) The listener's own server, asked after TTML
        // and ahead of the catalogs (Yingxia
        // `MusicLyricsLoader.onlineLyrics`,
        // `Sources/TVCore/MusicLyrics.swift:393-400`): its timed
        // lyrics replace the catalogs'; untimed text from it
        // never replaces timed lyrics, so it is left out here.
        if let api, let found = await api.lyrics(for: track), found.synced {
            return found
        }
        // The track's own platform first, then its other IDs.
        var platforms: [MusicPlatform] = []
        if let source = track.source, let platform = MusicPlatform(rawValue: source.rawValue) {
            platforms.append(platform)
        }
        for platform in (track.catalogIDs ?? [:]).keys where !platforms.contains(platform) {
            platforms.append(platform)
        }
        for platform in platforms {
            guard let songID = track.songID(for: platform) else { continue }
            if let lyrics = try? await lyricFetch(platform, songID) {
                return lyrics
            }
        }
        // No ID worked (or there was no ID to try): keyword search.
        if let lyrics = await keywordFallback(track: track) {
            return lyrics
        }
        return nil
    }

    /// Keyword-search fallback: the cleaned primary title alone
    /// first, then title + singer when a usable singer is known.
    /// Never the raw messy title, never the channel name. QQ first
    /// when the track's own source is QQ, else NetEase first. Any
    /// search failure just means no lyric; a candidate that is not
    /// the same recording never lends its lyric.
    private func keywordFallback(track: PlaylistTrack) async -> Lyrics? {
        let primary = Self.primaryTitle(for: track.title)
        guard !MusicMatching.normalize(primary).isEmpty else { return nil }
        for query in Self.searchQueries(for: track, primaryTitle: primary) {
            for catalog in orderedFallbackCatalogs(for: track) {
                guard let results = try? await catalog.search(query, page: 1) else { continue }
                if let lyrics = await bestMatch(from: Array(results.prefix(5)), track: track, catalog: catalog) {
                    return lyrics
                }
            }
        }
        return nil
    }

    /// The best lyric among one search page's candidates. Title
    /// and version tags must match; then a usable artist signal
    /// takes the first artist-matching candidate with a close
    /// duration, while no artist signal takes the nearest by
    /// duration within Yingxia's tolerance `max(3s, 2%)`
    /// (`MusicMatching.swift:91`) — versions of one song run
    /// long or short, but a 45 s window matched the wrong
    /// recording outright. Nil when nothing qualifies.
    private func bestMatch(from candidates: [PlaylistTrack], track: PlaylistTrack, catalog: any MusicCatalogSource) async -> Lyrics? {
        let gated = candidates.filter { Self.titleAndVersionMatch(track: track, candidate: $0) }
        guard !gated.isEmpty else { return nil }
        if Self.artistSignal(for: track).hasSignal {
            for candidate in gated where Self.isLyricMatch(track: track, candidate: candidate) {
                guard let songID = candidate.songID(for: catalog.platform) else { continue }
                if let lyrics = try? await lyricFetch(catalog.platform, songID) { return lyrics }
            }
            return nil
        }
        let ranked = gated.compactMap { candidate -> (PlaylistTrack, Double)? in
            guard let trackDuration = track.durationSeconds,
                  let candidateDuration = candidate.durationSeconds else { return nil }
            return (candidate, abs(trackDuration - candidateDuration))
        }.sorted { $0.1 < $1.1 }
        guard let (best, diff) = ranked.first,
              let trackDuration = track.durationSeconds,
              diff <= max(3, 0.02 * max(trackDuration, best.durationSeconds ?? trackDuration)) else { return nil }
        guard let songID = best.songID(for: catalog.platform) else { return nil }
        return try? await lyricFetch(catalog.platform, songID)
    }

    /// Search queries, cleanest first: the cleaned primary title
    /// alone, then title + singer when a usable singer is known.
    /// Never the raw messy title, never the channel name.
    private static func searchQueries(for track: PlaylistTrack, primaryTitle: String) -> [String] {
        var queries = [primaryTitle]
        if let singer = usableSinger(for: track) {
            let combined = "\(primaryTitle) \(singer)"
            if combined != primaryTitle { queries.append(combined) }
        }
        return queries
    }

    /// The singer to refine a search with: the artist split out of
    /// an "Artist - Title" title, or the artist field when the title
    /// did not come from 《》 and the track is not YouTube-originated
    /// (a YouTube artist field is the channel/uploader, not the
    /// singer). Nil when there is no usable singer.
    private static func usableSinger(for track: PlaylistTrack) -> String? {
        if extractBookTitle(from: track.title) != nil { return nil }
        let stripped = stripVideoSuffix(from: track.title)
        if let split = splitArtistTitle(from: stripped) {
            let artist = split.artist.trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty { return artist }
        }
        if track.effectiveSource != .youtube,
           let artist = track.artist?.trimmingCharacters(in: .whitespaces), !artist.isEmpty {
            return artist
        }
        return nil
    }

    /// Fallback catalog order: QQ first when the track's own source
    /// is QQ, else NetEase first; anything else keeps its place
    /// after those two.
    private func orderedFallbackCatalogs(for track: PlaylistTrack) -> [any MusicCatalogSource] {
        let qqFirst = track.source == .qq
        func rank(_ platform: MusicPlatform) -> Int {
            if platform == .qq { return qqFirst ? 0 : 1 }
            if platform == .netease { return qqFirst ? 1 : 0 }
            return 2
        }
        return catalogs.sorted { rank($0.platform) < rank($1.platform) }
    }

    /// Whether a search candidate may lend its lyric to the track.
    ///
    /// Title: the candidate's normalized title must equal one of
    /// the track's title forms — the 《》 song title, the first
    /// " | " segment, the song title split out of an
    /// "Artist - Title" YouTube title, or the raw title with
    /// video/quality tags stripped. Artist: when the track carries
    /// a usable artist signal (its artist field or a split-out
    /// artist, and the title did not come from 《》), the
    /// candidate's artist must equal it — a named artist that
    /// differs is a contradiction, not a missing signal, and no
    /// duration rescues it. When the title came from 《》, the
    /// artist field is the uploader channel, not a singer, so
    /// there is no artist signal at all: versions of the same
    /// song run long or short, so the closest duration within
    /// Yingxia's tolerance `max(3s, 2%)` counts. Strong
    /// version tags must agree; with a real artist signal the
    /// durations must still agree within the same tolerance.
    static func isLyricMatch(track: PlaylistTrack, candidate: PlaylistTrack) -> Bool {
        guard titleAndVersionMatch(track: track, candidate: candidate) else { return false }
        let signal = artistSignal(for: track)
        let candidateArtist = MusicMatching.normalize(candidate.artist ?? "")
        // The equality is still tried (a candidate naming the
        // channel or the split artist counts), but it never gates
        // the match when there is no usable signal.
        let artistMatches = !candidateArtist.isEmpty && signal.names.contains(candidateArtist)
        let durationDiff: Double? = {
            guard let da = track.durationSeconds, let db = candidate.durationSeconds else { return nil }
            return abs(da - db)
        }()
        // Yingxia's duration tolerance (`MusicMatching.swift:91`):
        // `max(3s, 2%)` of the longer duration.
        let tolerance: Double = {
            guard let da = track.durationSeconds, let db = candidate.durationSeconds else { return 3 }
            return max(3, 0.02 * max(da, db))
        }()
        if signal.hasSignal {
            guard artistMatches else { return false }
            if let diff = durationDiff, diff > tolerance { return false }
            return true
        }
        // No usable artist signal: durations are the only
        // evidence, and both must be known.
        guard let diff = durationDiff, diff <= tolerance else { return false }
        return true
    }

    /// Title + version gate shared by the matcher and the ranker:
    /// the candidate's normalized title must equal one of the
    /// track's title forms, and strong version tags must agree.
    /// Pure.
    static func titleAndVersionMatch(track: PlaylistTrack, candidate: PlaylistTrack) -> Bool {
        let candidateTitle = MusicMatching.normalize(candidate.title)
        guard !candidateTitle.isEmpty,
              titleCandidates(for: track.title).contains(where: { MusicMatching.normalize($0) == candidateTitle }) else { return false }
        let tagsA = MusicVersionTag.tags(in: track.title)
        let tagsB = MusicVersionTag.tags(in: candidate.title)
        if tagsA.intersection(MusicVersionTag.strong) != tagsB.intersection(MusicVersionTag.strong) { return false }
        if !tagsA.isEmpty, !tagsB.isEmpty, tagsA != tagsB { return false }
        return true
    }

    /// The artist evidence for a track: whether the artist field
    /// or a split-out artist is a usable singer signal, and the
    /// normalized names to compare against. A 《》 title means the
    /// artist field is the uploader channel and the split is
    /// description punctuation, not a singer — no signal. Pure.
    private static func artistSignal(for track: PlaylistTrack) -> (hasSignal: Bool, names: [String]) {
        let trackArtist = MusicMatching.normalize(track.artist ?? "")
        let splitArtist = splitArtistTitle(from: stripVideoSuffix(from: track.title))
            .map { MusicMatching.normalize($0.artist) } ?? ""
        let names = [trackArtist, splitArtist].filter { !$0.isEmpty }
        let hasSignal = extractBookTitle(from: track.title) == nil && !names.isEmpty
        return (hasSignal, names)
    }

    /// The song title inside 《...》 in a Chinese video title
    /// ("《不能成情人》- 深情粤语女声翻唱 | …" → "不能成情人").
    /// Chinese uploaders put the song name in 《》; the rest is
    /// description, singer notes and quality tags. Pure.
    private static func extractBookTitle(from title: String) -> String? {
        guard let open = title.firstIndex(of: "《"),
              let close = title[open...].firstIndex(of: "》"),
              close > title.index(after: open) else { return nil }
        let inner = title[title.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
        return inner.isEmpty ? nil : inner
    }

    /// The cleaned primary title to search with: the 《》 song
    /// title first; else the song part of the first " | " segment
    /// (or that segment itself); else the song title split out of
    /// an "Artist - Title" title; else the raw title with
    /// video/quality tags stripped. Pure.
    private static func primaryTitle(for title: String) -> String {
        if let book = extractBookTitle(from: title) { return book }
        let stripped = stripVideoSuffix(from: title)
        if stripped.contains(" | ") {
            let first = stripped.components(separatedBy: " | ").first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if let split = splitArtistTitle(from: first) { return split.title }
            return first
        }
        if let split = splitArtistTitle(from: stripped) { return split.title }
        return stripped
    }

    /// The track's title forms, in order, deduped by normalized
    /// form, empties dropped: the 《》 song title; the first
    /// " | " segment with trailing video/quality tags stripped;
    /// the song title split out of an "Artist - Title" title;
    /// the raw title with trailing video/quality tags stripped.
    /// A candidate matches when its normalized title equals any
    /// of these. Pure.
    private static func titleCandidates(for title: String) -> [String] {
        var forms: [String] = []
        func add(_ form: String) {
            let trimmed = form.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            let normalized = MusicMatching.normalize(trimmed)
            guard !normalized.isEmpty else { return }
            guard !forms.contains(where: { MusicMatching.normalize($0) == normalized }) else { return }
            forms.append(trimmed)
        }
        if let book = extractBookTitle(from: title) { add(book) }
        if title.contains(" | ") {
            let first = title.components(separatedBy: " | ").first ?? ""
            add(stripVideoSuffix(from: first))
        }
        let stripped = stripVideoSuffix(from: title)
        if let split = splitArtistTitle(from: stripped) { add(split.title) }
        add(stripped)
        return forms
    }

    /// Bracketed video tags at the end of a YouTube title
    /// ("(Official Video)", "[Official MV]", "(Lyrics)", …),
    /// lowercased for comparison. A version tag such as "(Live)"
    /// is NOT here — it stays for the strong-tag rule.
    private static let videoSuffixTags: Set<String> = [
        "official video", "official audio", "official music video",
        "official mv", "official lyric video", "official lyrics",
        "music video", "lyrics", "lyric video", "audio",
    ]

    /// Quality/format tokens that mark a trailing bracket group
    /// as a tag, not a title ("(High-Quality Audio)", "(4K)",
    /// "(HD)"). Short tokens match as whole words, so
    /// "(Childhood)" or "(Behind the Scenes)" does not strip;
    /// the "high-quality" phrase matches as a substring.
    private static let qualityTokens: Set<String> = ["hq", "4k", "8k", "hd", "uhd"]

    /// Whether a lowercased bracket inner text is a quality /
    /// format tag. Pure.
    private static func isQualityTag(_ inner: String) -> Bool {
        if inner.contains("high-quality") || inner.contains("high quality") { return true }
        let words = inner.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return words.contains { qualityTokens.contains(String($0)) }
    }

    /// The title with trailing video/quality tags removed,
    /// repeatedly ("晴天 (Official Video)" → "晴天",
    /// "晴天 (High-Quality Audio)" → "晴天"). Pure.
    private static func stripVideoSuffix(from title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespaces)
        while let stripped = stripOneTrailingVideoTag(from: text) {
            text = stripped
        }
        return text
    }

    /// One trailing bracketed group removed when its inner text is
    /// a video tag or a quality/format tag; nil when the title
    /// does not end in a bracketed group or the group is not a
    /// tag. Pure.
    private static func stripOneTrailingVideoTag(from title: String) -> String? {
        let text = title.trimmingCharacters(in: .whitespaces)
        guard let last = text.unicodeScalars.last, MusicBrackets.isCloser(last) else { return nil }
        var depth = 0
        var openerIndex: String.Index?
        var idx = text.endIndex
        while idx > text.startIndex {
            idx = text.index(before: idx)
            guard let scalar = text[idx].unicodeScalars.first else { continue }
            if MusicBrackets.isCloser(scalar) {
                depth += 1
            } else if MusicBrackets.isOpener(scalar) {
                depth -= 1
                if depth == 0 {
                    openerIndex = idx
                    break
                }
            }
        }
        guard let opener = openerIndex else { return nil }
        let inner = text[text.index(after: opener)..<text.index(before: text.endIndex)]
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        guard videoSuffixTags.contains(inner) || isQualityTag(inner) else { return nil }
        return text[..<opener].trimmingCharacters(in: .whitespaces)
    }

    /// Artist–title separators in a YouTube title ("周杰伦 - 晴天",
    /// "周杰伦：晴天", "晴天 | 周杰伦"). Dashes only count with
    /// spaces around them (" - "), so "G-Dragon" does not split;
    /// ":" and "|" count bare (segments are trimmed).
    private static let artistTitleSeparators: [String] = [
        " - ", " – ", " — ", "：", ":", "|", "／", " / ",
    ]

    /// Split an "Artist - Title" title into artist and song
    /// title: the first segment is the artist, the last the song.
    /// Nil when there is no separator outside brackets, so
    /// "晴天 (Live: 现场版)" does not split. Pure.
    private static func splitArtistTitle(from title: String) -> (artist: String, title: String)? {
        var segments: [String] = []
        var depth = 0
        var segmentStart = title.startIndex
        var idx = title.startIndex
        while idx < title.endIndex {
            guard let scalar = title[idx].unicodeScalars.first else {
                idx = title.index(after: idx)
                continue
            }
            if MusicBrackets.isOpener(scalar) {
                depth += 1
            } else if MusicBrackets.isCloser(scalar) {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                var matched: String?
                for separator in artistTitleSeparators where title[idx...].hasPrefix(separator) {
                    matched = separator
                    break
                }
                if let separator = matched {
                    segments.append(String(title[segmentStart..<idx]))
                    idx = title.index(idx, offsetBy: separator.count)
                    segmentStart = idx
                    continue
                }
            }
            idx = title.index(after: idx)
        }
        segments.append(String(title[segmentStart..<title.endIndex]))
        let trimmed = segments
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard trimmed.count >= 2 else { return nil }
        return (artist: trimmed.first!, title: trimmed.last!)
    }
}

// MARK: - Mirrored lyrics (Yingxia `MusicLyricsChoice` imported store)

/// The user's own lyrics, keyed by track identity (platform +
/// song ID, same key as FavoritesStore). Persisted as one JSON
/// file in the module's data directory — the same pattern as
/// PlaylistStore (atomic write, ISO-8601 dates, a corrupt file
/// reads as empty rather than crashing the plugin).
public struct MirroredLyrics: Codable, Sendable {
    /// track key → pasted/corrected LRC text.
    public var entries: [String: String]

    public init(entries: [String: String] = [:]) {
        self.entries = entries
    }
}

public actor LyricsMirrorStore {
    public let directory: URL
    private var fileURL: URL { directory.appendingPathComponent("lyrics-mirror.json") }

    public init(directory: URL) {
        self.directory = directory
    }

    /// Track identity, same key as FavoritesStore.trackKey.
    public static func trackKey(_ track: PlaylistTrack) -> String {
        "\(track.effectiveSource.rawValue):\(track.videoId)"
    }

    /// The mirrored lyric for a track, parsed, or nil.
    public func lyrics(for track: PlaylistTrack) -> Lyrics? {
        guard let text = load().entries[Self.trackKey(track)] else { return nil }
        let lines = LyricParser.parseLRC(text)
        guard !lines.isEmpty else { return nil }
        return Lyrics(lines: lines, sourceLabel: "", isMirrored: true)
    }

    /// The raw mirrored LRC text for the editor, or nil.
    public func rawText(for track: PlaylistTrack) -> String? {
        load().entries[Self.trackKey(track)]
    }

    /// Save (or replace) a mirrored lyric. Throws on a write
    /// failure; an empty text deletes the entry instead.
    public func save(_ text: String, for track: PlaylistTrack) throws {
        var mirrored = load()
        let key = Self.trackKey(track)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            mirrored.entries.removeValue(forKey: key)
        } else {
            mirrored.entries[key] = text
        }
        try save(mirrored)
    }

    /// Delete the mirrored lyric (back to the online lyric).
    public func remove(for track: PlaylistTrack) throws {
        var mirrored = load()
        mirrored.entries.removeValue(forKey: Self.trackKey(track))
        try save(mirrored)
    }

    public func load() -> MirroredLyrics {
        guard let data = try? Data(contentsOf: fileURL) else { return MirroredLyrics() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let mirrored = try? decoder.decode(MirroredLyrics.self, from: data) else {
            return MirroredLyrics()
        }
        return mirrored
    }

    private func save(_ mirrored: MirroredLyrics) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(mirrored)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Imported lyrics (Yingxia `MusicImportedLyricsStore`,
// `Sources/TVCore/MusicLyricsChoice.swift:184-246`)
//
// TTML lyrics imported from a file for one song (the picker’s
// “Import TTML…” row): the parsed lyric, kept as JSON in one
// file in the module’s data directory — the same pattern as
// `LyricsMirrorStore` (atomic write; a corrupt file reads as
// empty rather than crashing the plugin). Kept apart from the
// mirror: the mirror is hand-edited text, an import is a file’s
// word timings, and the picker’s Automatic row clears the import
// while “Restore online lyrics” clears the mirror. One file per
// song would be a file per song; one JSON file keyed by track
// keeps the store to a single file like the mirror’s.

public struct ImportedLyrics: Codable, Sendable {
    /// track key → the imported lyric, with its word timings.
    public var entries: [String: Lyrics]

    public init(entries: [String: Lyrics] = [:]) {
        self.entries = entries
    }
}

public actor LyricsImportedStore {
    public let directory: URL
    private var fileURL: URL { directory.appendingPathComponent("lyrics-imported.json") }
    /// An import’s lyric as JSON stays well under this (Yingxia’s
    /// `fileLimit` is 2,000,000).
    public static let fileLimit = 2_000_000

    public init(directory: URL) {
        self.directory = directory
    }

    /// Track identity, same key as `LyricsMirrorStore.trackKey`.
    public static func trackKey(_ track: PlaylistTrack) -> String {
        LyricsMirrorStore.trackKey(track)
    }

    /// The imported lyric for a track, or nil.
    public func lyrics(for track: PlaylistTrack) -> Lyrics? {
        load().entries[Self.trackKey(track)]
    }

    /// Whether the track has an imported lyric (only a saved
    /// per-song import selects the import row, not lyrics that
    /// merely carry a file name — Yingxia
    /// `MusicLyricsPreferences.hasImportedLyrics`).
    public func contains(_ track: PlaylistTrack) -> Bool {
        load().entries[Self.trackKey(track)] != nil
    }

    /// Keeps `lyrics` for the song in place of any lyrics picked
    /// from the catalogs; nil forgets them. False when the lyric
    /// is too big to keep or can’t be written (Yingxia
    /// `MusicLyricsPreferences.setImportedLyrics`).
    @discardableResult public func save(_ lyrics: Lyrics?, for track: PlaylistTrack) -> Bool {
        var imported = load()
        let key = Self.trackKey(track)
        guard let lyrics else {
            imported.entries.removeValue(forKey: key)
            return (try? save(imported)) != nil
        }
        guard let data = try? JSONEncoder().encode(lyrics), data.count <= Self.fileLimit else { return false }
        imported.entries[key] = lyrics
        return (try? save(imported)) != nil
    }

    public func load() -> ImportedLyrics {
        guard let data = try? Data(contentsOf: fileURL) else { return ImportedLyrics() }
        guard let imported = try? JSONDecoder().decode(ImportedLyrics.self, from: data) else {
            return ImportedLyrics()
        }
        return imported
    }

    private func save(_ imported: ImportedLyrics) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(imported)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
