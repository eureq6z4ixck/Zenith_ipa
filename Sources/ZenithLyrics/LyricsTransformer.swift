import Foundation
import ZenithCore

/// On-device Romanization using CoreFoundation `CFStringTransform` (zero network required)
/// plus optional AI lyrics translation chain (Gemini / Groq / OpenRouter).
public enum LyricsTransformer {

    public static func romanize(_ text: String) -> String {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        return mutable as String
    }

    public static func applyRomanization(to lyrics: SyncedLyrics) -> SyncedLyrics {
        var copy = lyrics
        copy.lines = lyrics.lines.map { line in
            var l = line
            if !line.isInstrumentalGap {
                let rom = romanize(line.text)
                if rom.caseInsensitiveCompare(line.text) != .orderedSame {
                    l.romanizedText = rom
                }
            }
            return l
        }
        return copy
    }

    public static func translate(
        lyrics: SyncedLyrics,
        targetLanguage: String,
        provider: AiTranslationProvider,
        apiKey: String
    ) async -> SyncedLyrics? {
        guard provider != .off, !apiKey.isEmpty else { return nil }
        let numbered = lyrics.lines.enumerated()
            .filter { !$0.element.isInstrumentalGap }
            .map { "\($0.offset)|\($0.element.text)" }
            .joined(separator: "\n")

        let prompt = """
        Translate the following song lyrics into \(targetLanguage).
        Keep the exact `index|translation` format, one line per input line, no commentary.

        \(numbered)
        """

        let responseText: String?
        switch provider {
        case .gemini:
            responseText = await callGemini(prompt: prompt, apiKey: apiKey)
        case .groq:
            responseText = await callOpenAICompatible(
                url: "https://api.groq.com/openai/v1/chat/completions",
                model: "llama-3.3-70b-versatile",
                prompt: prompt,
                apiKey: apiKey
            )
        case .openRouter:
            responseText = await callOpenAICompatible(
                url: "https://openrouter.ai/api/v1/chat/completions",
                model: "google/gemini-2.0-flash-001",
                prompt: prompt,
                apiKey: apiKey
            )
        case .off:
            return nil
        }

        guard let responseText else { return nil }
        var map: [Int: String] = [:]
        for line in responseText.components(separatedBy: .newlines) {
            let parts = line.split(separator: "|", maxSplits: 1)
            if parts.count == 2, let idx = Int(parts[0].trimmingCharacters(in: .whitespaces)) {
                map[idx] = parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        var updated = lyrics
        updated.lines = lyrics.lines.enumerated().map { idx, line in
            var l = line
            if let tr = map[idx] { l.translatedText = tr }
            return l
        }
        return updated
    }

    private static func callGemini(prompt: String, apiKey: String) async -> String? {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=\(apiKey)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "contents": [["parts": [["text": prompt]]]]
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return nil
        }
        return parts.first?["text"] as? String
    }

    private static func callOpenAICompatible(url: String, model: String, prompt: String, apiKey: String) async -> String? {
        guard let endpoint = URL(string: url) else { return nil }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model,
            "messages": [["role": "user", "content": prompt]]
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any] else {
            return nil
        }
        return msg["content"] as? String
    }
}
