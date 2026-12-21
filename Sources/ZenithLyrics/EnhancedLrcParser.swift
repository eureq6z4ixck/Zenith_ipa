import Foundation

/// Parses Enhanced ("A2") word-synced LRC and standard line-synced LRC.
/// Mirrors upstream Zenith `EnhancedLrc.kt`, including HTML entity decoding.
public enum EnhancedLrcParser {
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\[(\d{1,3}):(\d{2})[.:](\d{2,3})\](.*)$"#)
    private static let wordRegex = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})[.:](\d{2,3})>([^<]*)"#)
    private static let tailMs: Int64 = 800

    public static func parse(_ raw: String, providerName: String = "LRC") -> SyncedLyrics? {
        let wordSynced = parseEnhanced(raw)
        if !wordSynced.isEmpty {
            return SyncedLyrics(providerName: providerName, syncKind: .word, lines: withInstrumentalGaps(wordSynced))
        }
        let lineSynced = parseStandard(raw)
        if !lineSynced.isEmpty {
            return SyncedLyrics(providerName: providerName, syncKind: .line, lines: withInstrumentalGaps(lineSynced))
        }
        let plainLines = raw.components(separatedBy: .newlines)
            .map { decodeEntities($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
        guard !plainLines.isEmpty else { return nil }
        let items = plainLines.enumerated().map { idx, line in
            LyricLine(startMs: Int64(idx * 3000), text: line)
        }
        return SyncedLyrics(providerName: providerName, syncKind: .plain, lines: items)
    }

    public static func parseEnhanced(_ raw: String) -> [LyricLine] {
        struct Row {
            let timeMs: Int64
            let wordMatches: [(startMs: Int64, text: String)]
            let plain: String
        }

        var rows: [Row] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            guard let m = lineRegex.firstMatch(in: trimmed, range: range),
                  let minStr = substring(trimmed, m.range(at: 1)),
                  let secStr = substring(trimmed, m.range(at: 2)),
                  let fracStr = substring(trimmed, m.range(at: 3)),
                  let rest = substring(trimmed, m.range(at: 4)) else {
                continue
            }
            let rowTime = timestampMs(minutes: minStr, seconds: secStr, fraction: fracStr)
            let restRange = NSRange(rest.startIndex..., in: rest)
            let matches = wordRegex.matches(in: rest, range: restRange).compactMap { wm -> (Int64, String)? in
                guard let wMin = substring(rest, wm.range(at: 1)),
                      let wSec = substring(rest, wm.range(at: 2)),
                      let wFrac = substring(rest, wm.range(at: 3)),
                      let text = substring(rest, wm.range(at: 4)) else {
                    return nil
                }
                return (timestampMs(minutes: wMin, seconds: wSec, fraction: wFrac), decodeEntities(text))
            }
            rows.append(Row(timeMs: rowTime, wordMatches: matches, plain: rest.trimmingCharacters(in: .whitespaces)))
        }

        guard rows.contains(where: { !$0.wordMatches.isEmpty }) else { return [] }
        rows.sort { $0.timeMs < $1.timeMs }

        var lines: [LyricLine] = []
        for (idx, row) in rows.enumerated() {
            if row.wordMatches.isEmpty {
                let text = decodeEntities(row.plain)
                if !text.isEmpty {
                    let end = (idx + 1 < rows.count) ? rows[idx + 1].timeMs : row.timeMs + 3500
                    lines.append(LyricLine(startMs: row.timeMs, endMs: end, text: text))
                }
                continue
            }
            let lineEnd = (idx + 1 < rows.count) ? rows[idx + 1].timeMs : (row.wordMatches.last!.startMs + tailMs)
            var words: [LyricWord] = []
            for (wi, wm) in row.wordMatches.enumerated() {
                let clean = wm.text.trimmingCharacters(in: .whitespaces)
                guard !clean.isEmpty else { continue }
                let wEnd = (wi + 1 < row.wordMatches.count) ? row.wordMatches[wi + 1].startMs : lineEnd
                words.append(LyricWord(id: "\(row.timeMs)_\(wi)_\(clean)", text: clean, startMs: wm.startMs, endMs: max(wm.startMs + 80, wEnd)))
            }
            guard !words.isEmpty else { continue }
            let joined = words.map(\.text).joined(separator: " ")
            let start = min(row.timeMs, words.first!.startMs)
            lines.append(LyricLine(startMs: start, endMs: lineEnd, text: joined, words: words))
        }
        return lines
    }

    public static func parseStandard(_ raw: String) -> [LyricLine] {
        var rows: [(Int64, String, LyricAlignment)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            guard let m = lineRegex.firstMatch(in: trimmed, range: range),
                  let minStr = substring(trimmed, m.range(at: 1)),
                  let secStr = substring(trimmed, m.range(at: 2)),
                  let fracStr = substring(trimmed, m.range(at: 3)),
                  let rest = substring(trimmed, m.range(at: 4)) else {
                continue
            }
            var text = decodeEntities(rest.trimmingCharacters(in: .whitespaces))
            var alignment: LyricAlignment = .leading
            if text.hasPrefix("v2:") {
                alignment = .trailing
                text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if text.hasPrefix("v1:") {
                text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            }
            guard !text.isEmpty else { continue }
            rows.append((timestampMs(minutes: minStr, seconds: secStr, fraction: fracStr), text, alignment))
        }
        rows.sort { $0.0 < $1.0 }
        return rows.enumerated().map { idx, row in
            let end = (idx + 1 < rows.count) ? rows[idx + 1].0 : (row.0 + 4000)
            return LyricLine(startMs: row.0, endMs: end, text: row.1, alignment: row.2)
        }
    }

    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        // Numeric hex entities &#x27;
        if let hexRegex = try? NSRegularExpression(pattern: #"&#x([0-9a-fA-F]+);"#) {
            let ns = result as NSString
            let matches = hexRegex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed()
            for m in matches {
                if let val = UInt32(ns.substring(with: m.range(at: 1)), radix: 16),
                   let scalar = Unicode.Scalar(val) {
                    result = (result as NSString).replacingCharacters(in: m.range, with: String(scalar))
                }
            }
        }
        // Numeric decimal entities &#39;
        if let decRegex = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
            let ns = result as NSString
            let matches = decRegex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed()
            for m in matches {
                if let val = UInt32(ns.substring(with: m.range(at: 1)), radix: 10),
                   let scalar = Unicode.Scalar(val) {
                    result = (result as NSString).replacingCharacters(in: m.range, with: String(scalar))
                }
            }
        }
        return result
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    public static func withInstrumentalGaps(_ lines: [LyricLine], thresholdMs: Int64 = 12_000) -> [LyricLine] {
        guard !lines.isEmpty else { return [] }
        var output: [LyricLine] = []
        for i in 0..<lines.count {
            let cur = lines[i]
            output.append(cur)
            if i + 1 < lines.count {
                let next = lines[i + 1]
                let gap = next.startMs - cur.endMs
                if gap >= thresholdMs {
                    output.append(LyricLine(
                        id: "gap_\(cur.endMs)",
                        startMs: cur.endMs + 800,
                        endMs: next.startMs - 500,
                        text: "•••",
                        isInstrumentalGap: true
                    ))
                }
            }
        }
        return output
    }

    private static func timestampMs(minutes: String, seconds: String, fraction: String) -> Int64 {
        let m = Int64(minutes) ?? 0
        let s = Int64(seconds) ?? 0
        let fRaw = Int64(fraction) ?? 0
        let fMs = fraction.count >= 3 ? fRaw : fRaw * 10
        return m * 60_000 + s * 1_000 + fMs
    }

    private static func substring(_ text: String, _ range: NSRange) -> String? {
        guard let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }
}
