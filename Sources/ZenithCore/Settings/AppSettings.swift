import Foundation
import Observation

// MARK: - Enums Matching Upstream Zenith

public enum DolbyAtmosMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case automatic
    case alwaysOn
    case off

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .alwaysOn: return "Always On"
        case .off: return "Off"
        }
    }
}

public enum AutomixPerformanceMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case balanced
    case highQuality
    case lowPower

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .balanced: return "Balanced"
        case .highQuality: return "High Quality"
        case .lowPower: return "Battery Saver"
        }
    }
}

public enum AiTranslationProvider: String, Codable, CaseIterable, Sendable, Identifiable {
    case off
    case gemini
    case groq
    case openRouter

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .gemini: return "Gemini"
        case .groq: return "Groq"
        case .openRouter: return "OpenRouter"
        }
    }
}

public enum ZenithAccentColor: String, Codable, CaseIterable, Sendable, Identifiable {
    case zenithBlue
    case appleRed
    case rosePink
    case coralOrange
    case amberGold
    case emeraldGreen
    case tealCyan
    case indigoViolet
    case amethystPurple
    case graphiteSilver

    public var id: String { rawValue }

    public var hex: String {
        switch self {
        case .zenithBlue: return "#2B8CFF"
        case .appleRed: return "#FA243C"
        case .rosePink: return "#FF4D6D"
        case .coralOrange: return "#FF7849"
        case .amberGold: return "#F5B700"
        case .emeraldGreen: return "#28CD6F"
        case .tealCyan: return "#2EC4B6"
        case .indigoViolet: return "#5E60CE"
        case .amethystPurple: return "#9B5DE5"
        case .graphiteSilver: return "#A8B0BC"
        }
    }

    public var displayName: String {
        switch self {
        case .zenithBlue: return "Zenith Blue"
        case .appleRed: return "Apple Red"
        case .rosePink: return "Rose Pink"
        case .coralOrange: return "Coral"
        case .amberGold: return "Amber"
        case .emeraldGreen: return "Emerald"
        case .tealCyan: return "Teal"
        case .indigoViolet: return "Indigo"
        case .amethystPurple: return "Amethyst"
        case .graphiteSilver: return "Graphite"
        }
    }
}

/// Exact 7-band manual equalizer presets matching upstream Zenith `EqualizerPreset.kt`.
public enum EqualizerPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case flat
    case acoustic
    case bassBoost
    case bassCut
    case vocal
    case trebleBoost
    case trebleCut
    case loudness
    case spokenWord
    case electronic
    case rock
    case hipHop
    case jazz
    case classical
    case smallSpeakers
    case lateNight
    case custom

    public var id: String { rawValue }

    public static let manualBandsHz: [Float] = [60, 150, 400, 1_000, 2_500, 6_000, 14_000]
    public static let slotCount: Int = 10
    public static let slotKinds: [Int32] = [1, 0, 0, 0, 0, 0, 2, 1, 0, 2]
    public static let slotFreqsHz: [Float] = [60, 150, 400, 1_000, 2_500, 6_000, 14_000, 250, 1_000, 4_000]

    public var bandsDb: [Float] {
        switch self {
        case .flat: return [0, 0, 0, 0, 0, 0, 0]
        case .acoustic: return [3, 1.5, 0, 1.5, 2.5, 2, 1]
        case .bassBoost: return [6, 4, 1.5, 0, 0, 0, 0]
        case .bassCut: return [-6, -4, -1.5, 0, 0, 0, 0]
        case .vocal: return [-3, -1.5, 1, 3.5, 3, 1, -1]
        case .trebleBoost: return [0, 0, 0, 0, 1.5, 3.5, 5]
        case .trebleCut: return [0, 0, 0, 0, -1.5, -3.5, -5]
        case .loudness: return [6, 3.5, 0, -1.5, -1, 2, 5]
        case .spokenWord: return [-5, -2.5, 1.5, 4, 3.5, 1.5, -2]
        case .electronic: return [5, 3, -1, 0, 1, 3, 4]
        case .rock: return [4, 2.5, -1, -1.5, 1, 3, 3.5]
        case .hipHop: return [6, 4, 0.5, -1, 0.5, 2, 2.5]
        case .jazz: return [3, 1.5, 0, 1, 1.5, 2, 2.5]
        case .classical: return [3, 2, 0, 0, 1, 2.5, 3]
        case .smallSpeakers: return [5, 4, 2, 0.5, 0, -1, -2]
        case .lateNight: return [3, 1, 0, 1.5, 1, -1, -3]
        case .custom: return []
        }
    }

    public var displayName: String {
        switch self {
        case .flat: return "Flat"
        case .acoustic: return "Acoustic"
        case .bassBoost: return "Bass Boost"
        case .bassCut: return "Bass Cut"
        case .vocal: return "Vocal"
        case .trebleBoost: return "Treble Boost"
        case .trebleCut: return "Treble Cut"
        case .loudness: return "Loudness"
        case .spokenWord: return "Spoken Word"
        case .electronic: return "Electronic"
        case .rock: return "Rock"
        case .hipHop: return "Hip-Hop"
        case .jazz: return "Jazz"
        case .classical: return "Classical"
        case .smallSpeakers: return "Small Speakers"
        case .lateNight: return "Late Night"
        case .custom: return "Custom"
        }
    }

    public static func matching(bandsDb: [Float]) -> EqualizerPreset {
        allCases.first { preset in
            preset != .custom &&
            preset.bandsDb.count == bandsDb.count &&
            zip(preset.bandsDb, bandsDb).allSatisfy { abs($0 - $1) < 0.05 }
        } ?? .custom
    }

    /// Computes makeup preamp attenuation (half of summed curve peak boost) matching `EqualizerCurve.kt`.
    public static func preampFor(gains10: [Float], qs10: [Float]) -> Float {
        var peak: Float = 0
        let points = 96
        for p in 0..<points {
            let fraction = Double(p) / Double(points - 1)
            let hz = Float(20.0 * pow(1000.0, fraction))
            var sum: Float = 0
            for slot in 0..<min(slotCount, min(gains10.count, qs10.count)) {
                sum += sectionGainDb(kind: slotKinds[slot], freq: slotFreqsHz[slot], gainDb: gains10[slot], q: qs10[slot], hz: hz)
            }
            if sum > peak { peak = sum }
        }
        return -peak * 0.5
    }

    private static func sectionGainDb(kind: Int32, freq: Float, gainDb: Float, q: Float, hz: Float) -> Float {
        if abs(gainDb) < 0.01 { return 0 }
        let a = pow(10.0, Double(gainDb) / 40.0)
        let a2 = a * a
        let x = Double(hz / freq)
        let x2 = x * x
        let qq = Double(max(q, 0.05) * max(q, 0.05))
        let mag: Double
        switch kind {
        case 1:
            let common = x2 * a / qq
            mag = a * sqrt(((a - x2) * (a - x2) + common) / ((1 - a * x2) * (1 - a * x2) + common))
        case 2:
            let common = x2 * a / qq
            mag = a * sqrt(((1 - a * x2) * (1 - a * x2) + common) / ((a - x2) * (a - x2) + common))
        default:
            let flat = (1 - x2) * (1 - x2)
            mag = sqrt((flat + x2 * a2 / qq) / (flat + x2 / (a2 * qq)))
        }
        return Float(20.0 * log10(max(mag, 1e-9)))
    }
}

public struct ExternalModuleConfig: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var baseURL: String
    public var apiKeyHeader: String?
    public var supportsDolbyAtmos: Bool
    public var supportsHiResFLAC: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        apiKeyHeader: String? = nil,
        supportsDolbyAtmos: Bool = true,
        supportsHiResFLAC: Bool = true,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.apiKeyHeader = apiKeyHeader
        self.supportsDolbyAtmos = supportsDolbyAtmos
        self.supportsHiResFLAC = supportsHiResFLAC
        self.isEnabled = isEnabled
    }
}

// MARK: - Persistent AppSettings (@Observable)

@MainActor
@Observable
public final class AppSettings {
    private let defaults: UserDefaults

    // Appearance & Liquid Glass
    public var accentColorChoice: ZenithAccentColor { didSet { save(accentColorChoice.rawValue, for: Keys.accentColor) } }
    public var useArtworkAccentTint: Bool { didSet { save(useArtworkAccentTint, for: Keys.artworkAccent) } }
    public var liquidGlassEnabled: Bool { didSet { save(liquidGlassEnabled, for: Keys.liquidGlass) } }
    public var frostedGlassMode: Bool { didSet { save(frostedGlassMode, for: Keys.frostedGlass) } }
    public var reduceDynamicBlur: Bool { didSet { save(reduceDynamicBlur, for: Keys.reduceBlur) } }
    public var reduceAnimation: Bool { didSet { save(reduceAnimation, for: Keys.reduceAnimation) } }
    public var rocklyFlowSwirlEnabled: Bool { didSet { save(rocklyFlowSwirlEnabled, for: Keys.rocklySwirl) } }
    public var animatedCanvasEnabled: Bool { didSet { save(animatedCanvasEnabled, for: Keys.animatedCanvas) } }

    // Audio, Dolby Atmos & Hi-Res
    public var dolbyAtmosMode: DolbyAtmosMode { didSet { save(dolbyAtmosMode.rawValue, for: Keys.dolbyAtmosMode) } }
    public var preferLosslessModule: Bool { didSet { save(preferLosslessModule, for: Keys.preferLossless) } }
    public var youtubePremium256Opus: Bool { didSet { save(youtubePremium256Opus, for: Keys.ytPremiumOpus) } }
    public var preferNativeSampleRateDAC: Bool { didSet { save(preferNativeSampleRateDAC, for: Keys.nativeSampleRate) } }
    public var crossfadeSeconds: Double { didSet { save(min(max(crossfadeSeconds, 0), 12), for: Keys.crossfadeSeconds) } }
    public var automixEnabled: Bool { didSet { save(automixEnabled, for: Keys.automixEnabled) } }
    public var automixPerformanceMode: AutomixPerformanceMode { didSet { save(automixPerformanceMode.rawValue, for: Keys.automixMode) } }

    // Equalizer (7 manual bands driving Rust 10-slot SVF cascade)
    public var equalizerEnabled: Bool { didSet { save(equalizerEnabled, for: Keys.eqEnabled) } }
    public var equalizerPreset: EqualizerPreset { didSet { save(equalizerPreset.rawValue, for: Keys.eqPreset) } }
    public var equalizerBandGains: [Float] { didSet { saveJSON(equalizerBandGains, for: Keys.eqBands) } }
    public var equalizerBalance: Float { didSet { save(min(max(equalizerBalance, -1), 1), for: Keys.eqBalance) } }

    // Lyrics
    public var preferredLyricsProvider: String { didSet { save(preferredLyricsProvider, for: Keys.lyricsProvider) } }
    public var globalLyricsOffsetMs: Int { didSet { save(globalLyricsOffsetMs, for: Keys.lyricsOffsetMs) } }
    public var romanizeLyrics: Bool { didSet { save(romanizeLyrics, for: Keys.romanizeLyrics) } }
    public var aiTranslationProvider: AiTranslationProvider { didSet { save(aiTranslationProvider.rawValue, for: Keys.aiTranslateProvider) } }
    public var translationTargetLanguage: String { didSet { save(translationTargetLanguage, for: Keys.translationLang) } }

    // Modules, Hybrid Cipher & Integrations
    public var externalAudioModules: [ExternalModuleConfig] { didSet { saveJSON(externalAudioModules, for: Keys.externalModules) } }
    public var cipherFallbackEndpoint: String { didSet { save(cipherFallbackEndpoint, for: Keys.cipherFallback) } }
    public var listenTogetherServerURL: String { didSet { save(listenTogetherServerURL, for: Keys.partyServer) } }
    public var lastFmEnabled: Bool { didSet { save(lastFmEnabled, for: Keys.lastFm) } }
    public var discordRpcEnabled: Bool { didSet { save(discordRpcEnabled, for: Keys.discordRpc) } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.accentColorChoice = ZenithAccentColor(rawValue: defaults.string(forKey: Keys.accentColor) ?? "") ?? .zenithBlue
        self.useArtworkAccentTint = defaults.object(forKey: Keys.artworkAccent) as? Bool ?? true
        self.liquidGlassEnabled = defaults.object(forKey: Keys.liquidGlass) as? Bool ?? true
        self.frostedGlassMode = defaults.object(forKey: Keys.frostedGlass) as? Bool ?? false
        self.reduceDynamicBlur = defaults.object(forKey: Keys.reduceBlur) as? Bool ?? false
        self.reduceAnimation = defaults.object(forKey: Keys.reduceAnimation) as? Bool ?? false
        self.rocklyFlowSwirlEnabled = defaults.object(forKey: Keys.rocklySwirl) as? Bool ?? true
        self.animatedCanvasEnabled = defaults.object(forKey: Keys.animatedCanvas) as? Bool ?? true

        self.dolbyAtmosMode = DolbyAtmosMode(rawValue: defaults.string(forKey: Keys.dolbyAtmosMode) ?? "") ?? .automatic
        self.preferLosslessModule = defaults.object(forKey: Keys.preferLossless) as? Bool ?? true
        self.youtubePremium256Opus = defaults.object(forKey: Keys.ytPremiumOpus) as? Bool ?? false
        self.preferNativeSampleRateDAC = defaults.object(forKey: Keys.nativeSampleRate) as? Bool ?? true
        self.crossfadeSeconds = defaults.object(forKey: Keys.crossfadeSeconds) as? Double ?? 4.0
        self.automixEnabled = defaults.object(forKey: Keys.automixEnabled) as? Bool ?? false
        self.automixPerformanceMode = AutomixPerformanceMode(rawValue: defaults.string(forKey: Keys.automixMode) ?? "") ?? .balanced

        self.equalizerEnabled = defaults.object(forKey: Keys.eqEnabled) as? Bool ?? false
        self.equalizerPreset = EqualizerPreset(rawValue: defaults.string(forKey: Keys.eqPreset) ?? "") ?? .flat
        self.equalizerBandGains = Self.loadJSON([Float].self, defaults: defaults, key: Keys.eqBands) ?? Array(repeating: 0, count: 7)
        self.equalizerBalance = defaults.object(forKey: Keys.eqBalance) as? Float ?? 0

        self.preferredLyricsProvider = defaults.string(forKey: Keys.lyricsProvider) ?? "Auto"
        self.globalLyricsOffsetMs = defaults.object(forKey: Keys.lyricsOffsetMs) as? Int ?? 0
        self.romanizeLyrics = defaults.object(forKey: Keys.romanizeLyrics) as? Bool ?? false
        self.aiTranslationProvider = AiTranslationProvider(rawValue: defaults.string(forKey: Keys.aiTranslateProvider) ?? "") ?? .off
        self.translationTargetLanguage = defaults.string(forKey: Keys.translationLang) ?? "th"

        self.externalAudioModules = Self.loadJSON([ExternalModuleConfig].self, defaults: defaults, key: Keys.externalModules) ?? []
        self.cipherFallbackEndpoint = defaults.string(forKey: Keys.cipherFallback) ?? ""
        self.listenTogetherServerURL = defaults.string(forKey: Keys.partyServer) ?? ""
        self.lastFmEnabled = defaults.object(forKey: Keys.lastFm) as? Bool ?? false
        self.discordRpcEnabled = defaults.object(forKey: Keys.discordRpc) as? Bool ?? false
    }

    public func applyEqualizerPreset(_ preset: EqualizerPreset) {
        equalizerPreset = preset
        if preset != .custom {
            equalizerBandGains = preset.bandsDb
        }
    }

    public func setEqualizerBand(index: Int, gainDb: Float) {
        guard equalizerBandGains.indices.contains(index) else { return }
        equalizerBandGains[index] = min(max(gainDb, -12), 12)
        equalizerPreset = EqualizerPreset.matching(bandsDb: equalizerBandGains)
    }

    /// Expands the 7 manual sliders into the 10-slot curve consumed by Rust `zenith_dsp`.
    public func equalizerSlots10() -> (gains: [Float], qs: [Float], preampDb: Float) {
        var gains = Array(repeating: Float(0), count: EqualizerPreset.slotCount)
        var qs = Array(repeating: Float(0.707), count: EqualizerPreset.slotCount)
        for i in 0..<min(7, equalizerBandGains.count) {
            gains[i] = equalizerBandGains[i]
            qs[i] = 1.0
        }
        let preamp = EqualizerPreset.preampFor(gains10: gains, qs10: qs)
        return (gains, qs, preamp)
    }

    public func exportBackupJSON() -> Data? {
        let payload = SettingsBackup(
            accentColorChoice: accentColorChoice,
            useArtworkAccentTint: useArtworkAccentTint,
            liquidGlassEnabled: liquidGlassEnabled,
            frostedGlassMode: frostedGlassMode,
            dolbyAtmosMode: dolbyAtmosMode,
            preferLosslessModule: preferLosslessModule,
            crossfadeSeconds: crossfadeSeconds,
            automixEnabled: automixEnabled,
            equalizerEnabled: equalizerEnabled,
            equalizerPreset: equalizerPreset,
            equalizerBandGains: equalizerBandGains,
            preferredLyricsProvider: preferredLyricsProvider,
            globalLyricsOffsetMs: globalLyricsOffsetMs,
            romanizeLyrics: romanizeLyrics,
            externalAudioModules: externalAudioModules,
            cipherFallbackEndpoint: cipherFallbackEndpoint,
            listenTogetherServerURL: listenTogetherServerURL
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(payload)
    }

    private func save(_ value: Any, for key: String) {
        defaults.set(value, forKey: key)
    }

    private func saveJSON<T: Encodable>(_ value: T, for key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private struct SettingsBackup: Codable {
        let accentColorChoice: ZenithAccentColor
        let useArtworkAccentTint: Bool
        let liquidGlassEnabled: Bool
        let frostedGlassMode: Bool
        let dolbyAtmosMode: DolbyAtmosMode
        let preferLosslessModule: Bool
        let crossfadeSeconds: Double
        let automixEnabled: Bool
        let equalizerEnabled: Bool
        let equalizerPreset: EqualizerPreset
        let equalizerBandGains: [Float]
        let preferredLyricsProvider: String
        let globalLyricsOffsetMs: Int
        let romanizeLyrics: Bool
        let externalAudioModules: [ExternalModuleConfig]
        let cipherFallbackEndpoint: String
        let listenTogetherServerURL: String
    }

    private enum Keys {
        static let accentColor = "zenith.appearance.accentColor"
        static let artworkAccent = "zenith.appearance.artworkAccent"
        static let liquidGlass = "zenith.appearance.liquidGlass"
        static let frostedGlass = "zenith.appearance.frostedGlass"
        static let reduceBlur = "zenith.appearance.reduceBlur"
        static let reduceAnimation = "zenith.appearance.reduceAnimation"
        static let rocklySwirl = "zenith.appearance.rocklySwirl"
        static let animatedCanvas = "zenith.appearance.animatedCanvas"
        static let dolbyAtmosMode = "zenith.audio.dolbyAtmosMode"
        static let preferLossless = "zenith.audio.preferLosslessModule"
        static let ytPremiumOpus = "zenith.audio.ytPremium256Opus"
        static let nativeSampleRate = "zenith.audio.nativeSampleRateDAC"
        static let crossfadeSeconds = "zenith.audio.crossfadeSeconds"
        static let automixEnabled = "zenith.audio.automixEnabled"
        static let automixMode = "zenith.audio.automixMode"
        static let eqEnabled = "zenith.eq.enabled"
        static let eqPreset = "zenith.eq.preset"
        static let eqBands = "zenith.eq.bands"
        static let eqBalance = "zenith.eq.balance"
        static let lyricsProvider = "zenith.lyrics.provider"
        static let lyricsOffsetMs = "zenith.lyrics.offsetMs"
        static let romanizeLyrics = "zenith.lyrics.romanize"
        static let aiTranslateProvider = "zenith.lyrics.aiProvider"
        static let translationLang = "zenith.lyrics.targetLang"
        static let externalModules = "zenith.modules.external"
        static let cipherFallback = "zenith.modules.cipherFallback"
        static let partyServer = "zenith.party.serverURL"
        static let lastFm = "zenith.integrations.lastFm"
        static let discordRpc = "zenith.integrations.discordRpc"
    }
}
