import Foundation

/// Apple Music-style TTML XML parser supporting per-word/syllable `<span begin="..." end="...">`
/// timings, background vocals (`ttm:role="x-bg"`), and duet alignment (`ttm:agent`).
public final class TtmlLyricsParser: NSObject, XMLParserDelegate {
    private var lines: [LyricLine] = []
    private var currentPBegin: Int64?
    private var currentPEnd: Int64?
    private var currentAgent: String?
    private var currentWords: [LyricWord] = []
    private var currentPText = ""
    private var currentSpanBegin: Int64?
    private var currentSpanEnd: Int64?
    private var currentSpanIsBg = false
    private var currentSpanText = ""
    private var insideSpan = false
    private var insideP = false

    public static func parse(_ xmlString: String, providerName: String = "TTML") -> SyncedLyrics? {
        guard let data = xmlString.data(using: .utf8) else { return nil }
        let delegate = TtmlLyricsParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), !delegate.lines.isEmpty else { return nil }
        let hasWords = delegate.lines.contains { !$0.words.isEmpty }
        return SyncedLyrics(
            providerName: providerName,
            syncKind: hasWords ? .word : .line,
            lines: EnhancedLrcParser.withInstrumentalGaps(delegate.lines)
        )
    }

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = elementName.components(separatedBy: ":").last ?? elementName
        if local == "p" {
            insideP = true
            currentPBegin = attributeDict["begin"].flatMap(Self.parseTimeMs)
            currentPEnd = attributeDict["end"].flatMap(Self.parseTimeMs)
            currentAgent = attributeDict["ttm:agent"] ?? attributeDict["agent"]
            currentWords.removeAll()
            currentPText = ""
        } else if local == "span", insideP {
            insideSpan = true
            currentSpanBegin = attributeDict["begin"].flatMap(Self.parseTimeMs)
            currentSpanEnd = attributeDict["end"].flatMap(Self.parseTimeMs)
            let role = attributeDict["ttm:role"] ?? attributeDict["role"] ?? ""
            currentSpanIsBg = (role == "x-bg")
            currentSpanText = ""
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideSpan {
            currentSpanText += string
        } else if insideP {
            currentPText += string
        }
    }

    public func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = elementName.components(separatedBy: ":").last ?? elementName
        if local == "span", insideSpan {
            let trimmed = EnhancedLrcParser.decodeEntities(currentSpanText.trimmingCharacters(in: .whitespacesAndNewlines))
            if !trimmed.isEmpty, let start = currentSpanBegin {
                let end = currentSpanEnd ?? (start + 450)
                currentWords.append(LyricWord(
                    text: trimmed,
                    startMs: start,
                    endMs: end,
                    isBackgroundVocal: currentSpanIsBg
                ))
            }
            if !currentSpanText.isEmpty {
                currentPText += currentSpanText
            }
            insideSpan = false
            currentSpanBegin = nil
            currentSpanEnd = nil
            currentSpanIsBg = false
            currentSpanText = ""
        } else if local == "p", insideP {
            if let start = currentPBegin {
                let fullText: String
                if !currentWords.isEmpty {
                    fullText = currentWords.filter { !$0.isBackgroundVocal }.map(\.text).joined(separator: " ")
                } else {
                    fullText = EnhancedLrcParser.decodeEntities(currentPText.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                if !fullText.isEmpty {
                    let alignment: LyricAlignment = (currentAgent == "v2") ? .trailing : .leading
                    lines.append(LyricLine(
                        startMs: start,
                        endMs: currentPEnd ?? currentWords.last?.endMs ?? (start + 4000),
                        text: fullText,
                        words: currentWords,
                        alignment: alignment
                    ))
                }
            }
            insideP = false
            currentPBegin = nil
            currentPEnd = nil
            currentAgent = nil
            currentWords.removeAll()
            currentPText = ""
        }
    }

    /// Parses TTML timestamps such as `01:23.456`, `0:12.34`, `83.45s`, or `12345ms`.
    public static func parseTimeMs(_ raw: String) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.hasSuffix("ms"), let val = Double(s.dropLast(2)) {
            return Int64(val)
        }
        if s.hasSuffix("s"), let val = Double(s.dropLast(1)) {
            return Int64(val * 1000.0)
        }
        let parts = s.components(separatedBy: ":")
        switch parts.count {
        case 3:
            guard let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) else { return nil }
            return Int64((h * 3600 + m * 60 + sec) * 1000.0)
        case 2:
            guard let m = Double(parts[0]), let sec = Double(parts[1]) else { return nil }
            return Int64((m * 60 + sec) * 1000.0)
        case 1:
            guard let sec = Double(parts[0]) else { return nil }
            return Int64(sec * 1000.0)
        default:
            return nil
        }
    }
}
