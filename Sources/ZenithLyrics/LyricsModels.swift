import Foundation

public enum LyricsSyncKind: String, Codable, Sendable {
    case word
    case line
    case plain
}

public enum LyricAlignment: String, Codable, Sendable {
    case leading
    case trailing
}

public struct LyricWord: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let text: String
    public let startMs: Int64
    public let endMs: Int64
    public let isBackgroundVocal: Bool

    public init(
        id: String? = nil,
        text: String,
        startMs: Int64,
        endMs: Int64,
        isBackgroundVocal: Bool = false
    ) {
        self.id = id ?? "\(startMs)_\(text)"
        self.text = text
        self.startMs = startMs
        self.endMs = max(startMs + 1, endMs)
        self.isBackgroundVocal = isBackgroundVocal
    }

    public func progress(at positionMs: Int64) -> Double {
        if positionMs <= startMs { return 0 }
        if positionMs >= endMs { return 1 }
        return Double(positionMs - startMs) / Double(max(1, endMs - startMs))
    }
}

public struct LyricLine: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let startMs: Int64
    public let endMs: Int64
    public let text: String
    public let words: [LyricWord]
    public let alignment: LyricAlignment
    public let isInstrumentalGap: Bool
    public var romanizedText: String?
    public var translatedText: String?

    public init(
        id: String? = nil,
        startMs: Int64,
        endMs: Int64? = nil,
        text: String,
        words: [LyricWord] = [],
        alignment: LyricAlignment = .leading,
        isInstrumentalGap: Bool = false,
        romanizedText: String? = nil,
        translatedText: String? = nil
    ) {
        self.id = id ?? "\(startMs)_\(text.prefix(16))"
        self.startMs = startMs
        self.endMs = endMs ?? words.last?.endMs ?? (startMs + 4000)
        self.text = text
        self.words = words
        self.alignment = alignment
        self.isInstrumentalGap = isInstrumentalGap
        self.romanizedText = romanizedText
        self.translatedText = translatedText
    }
}

public struct SyncedLyrics: Codable, Hashable, Sendable {
    public let providerName: String
    public let syncKind: LyricsSyncKind
    public var lines: [LyricLine]

    public init(providerName: String, syncKind: LyricsSyncKind, lines: [LyricLine]) {
        self.providerName = providerName
        self.syncKind = syncKind
        self.lines = lines
    }

    public func activeLineIndex(at positionMs: Int64) -> Int? {
        guard !lines.isEmpty else { return nil }
        var active: Int?
        for (idx, line) in lines.enumerated() {
            if line.startMs <= positionMs {
                active = idx
            } else {
                break
            }
        }
        return active
    }
}
