import SwiftUI
import WebKit
import ZenithAudioEngine
import ZenithCore
import ZenithInnerTube

/// Searchable, categorized Settings sheet covering Dolby Atmos, External Hi-Res Modules,
/// Rust 7-band Equalizer, Automix, iOS 26 Liquid Glass, Lyrics, and Google Sign-In.
public struct SettingsSheet: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var searchQuery = ""
    @State private var showGoogleSignIn = false
    @State private var isSignedIn = false
    @State private var newModuleName = ""
    @State private var newModuleURL = ""
    @State private var moduleTestResult: String?

    public init(coordinator: PlaybackCoordinator, settings: AppSettings) {
        self.coordinator = coordinator
        self.settings = settings
    }

    public var body: some View {
        NavigationStack {
            Form {
                // Account & Google Sync
                Section("Account") {
                    HStack {
                        Image(systemName: isSignedIn ? "checkmark.seal.fill" : "person.circle")
                            .foregroundStyle(isSignedIn ? .green : settings.accentColorChoice.color)
                        Text(isSignedIn ? "Signed in to YouTube Music" : "Not signed in")
                        Spacer()
                        Button(isSignedIn ? "Sign Out" : "Sign In") {
                            if isSignedIn {
                                Task {
                                    await GoogleAuthManager.shared.signOut()
                                    isSignedIn = false
                                }
                            } else {
                                showGoogleSignIn = true
                            }
                        }
                    }
                }

                // Dolby Atmos & Spatial Audio
                Section("Dolby Atmos & Hi-Res Audio") {
                    Picker("Dolby Atmos", selection: $settings.dolbyAtmosMode) {
                        ForEach(DolbyAtmosMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Toggle("Prefer Lossless / Atmos Module", isOn: $settings.preferLosslessModule)
                    Toggle("YouTube Premium Opus 256", isOn: $settings.youtubePremium256Opus)
                    Toggle("Native Sample Rate (USB DAC)", isOn: $settings.preferNativeSampleRateDAC)
                }

                // External Modules (Dolby Atmos ec-3 JOC / FLAC)
                Section("External Audio Modules") {
                    ForEach($settings.externalAudioModules) { $module in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(module.name).font(.subheadline.weight(.semibold))
                                Text(module.baseURL).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $module.isEnabled).labelsHidden()
                        }
                    }
                    .onDelete { settings.externalAudioModules.remove(atOffsets: $0) }

                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Module name (e.g. Hi-Res / Atmos)", text: $newModuleName)
                        TextField("https://your-module.example", text: $newModuleURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            Button("Add Module") {
                                let name = newModuleName.trimmingCharacters(in: .whitespaces)
                                let url = newModuleURL.trimmingCharacters(in: .whitespaces)
                                guard !name.isEmpty, !url.isEmpty else { return }
                                settings.externalAudioModules.append(ExternalModuleConfig(name: name, baseURL: url))
                                newModuleName = ""
                                newModuleURL = ""
                            }
                            Spacer()
                            if let last = settings.externalAudioModules.last {
                                Button("Test Last") {
                                    Task {
                                        let res = await PluggableModuleClient.shared.testModule(last)
                                        moduleTestResult = res.message
                                    }
                                }
                            }
                        }
                        if let moduleTestResult {
                            Text(moduleTestResult).font(.caption2).foregroundStyle(.secondary)
                        }
                    }

                    TextField("Cipher Fallback URL (optional)", text: $settings.cipherFallbackEndpoint)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                // Playback, Crossfade & Automix
                Section("Playback & Automix") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Crossfade")
                            Spacer()
                            Text(String(format: "%.1f s", settings.crossfadeSeconds))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.crossfadeSeconds, in: 0...12, step: 0.5)
                    }
                    Toggle("Automix (Beat-Matched)", isOn: $settings.automixEnabled)
                    Picker("Automix Mode", selection: $settings.automixPerformanceMode) {
                        ForEach(AutomixPerformanceMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                }

                // Rust 7-Band Equalizer
                Section("Equalizer (Rust DSP)") {
                    Toggle("Enable Equalizer", isOn: $settings.equalizerEnabled)
                        .onChange(of: settings.equalizerEnabled) { _, _ in coordinator.syncEqualizerSettings() }
                    Picker("Preset", selection: $settings.equalizerPreset) {
                        ForEach(EqualizerPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .onChange(of: settings.equalizerPreset) { _, newPreset in
                        settings.applyEqualizerPreset(newPreset)
                        coordinator.syncEqualizerSettings()
                    }
                    ForEach(0..<7, id: \.self) { idx in
                        let hz = Int(EqualizerPreset.manualBandsHz[idx])
                        let label = hz >= 1000 ? "\(hz / 1000) kHz" : "\(hz) Hz"
                        HStack {
                            Text(label).font(.caption.monospacedDigit()).frame(width: 52, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(settings.equalizerBandGains[idx]) },
                                    set: {
                                        settings.setEqualizerBand(index: idx, gainDb: Float($0))
                                        coordinator.syncEqualizerSettings()
                                    }
                                ),
                                in: -12...12,
                                step: 0.5
                            )
                            Text(String(format: "%+.1f", settings.equalizerBandGains[idx]))
                                .font(.caption2.monospacedDigit())
                                .frame(width: 38, alignment: .trailing)
                        }
                    }
                }

                // Appearance & Liquid Glass
                Section("Appearance & Liquid Glass") {
                    Toggle("iOS 26 Liquid Glass", isOn: $settings.liquidGlassEnabled)
                    Toggle("Frosted Glass Mode (Lighter)", isOn: $settings.frostedGlassMode)
                    Toggle("Rockly Flow Mesh Swirl", isOn: $settings.rocklyFlowSwirlEnabled)
                    Toggle("Animated Album Canvas", isOn: $settings.animatedCanvasEnabled)
                    Toggle("Reduce Dynamic Blur", isOn: $settings.reduceDynamicBlur)
                    Toggle("Reduce Animation", isOn: $settings.reduceAnimation)
                    Picker("Accent Color", selection: $settings.accentColorChoice) {
                        ForEach(ZenithAccentColor.allCases) { c in
                            Text(c.displayName).tag(c)
                        }
                    }
                }

                // Lyrics
                Section("Lyrics") {
                    Picker("Preferred Provider", selection: $settings.preferredLyricsProvider) {
                        ForEach(["Auto", "BetterLyrics", "BiniLyrics", "LyricsPlus", "LrcRed", "LRCLIB", "SimpMusic", "KuGou"], id: \.self) {
                            Text($0).tag($0)
                        }
                    }
                    Toggle("Romanize Lyrics (On-Device)", isOn: $settings.romanizeLyrics)
                    Picker("AI Translation", selection: $settings.aiTranslationProvider) {
                        ForEach(AiTranslationProvider.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                }
            }
            .searchable(text: $searchQuery, prompt: "Search settings")
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                isSignedIn = await GoogleAuthManager.shared.isSignedIn()
            }
            .sheet(isPresented: $showGoogleSignIn) {
                GoogleWebSignInSheet {
                    showGoogleSignIn = false
                    Task { isSignedIn = await GoogleAuthManager.shared.isSignedIn() }
                }
            }
        }
    }
}

/// `WKWebView` sign-in sheet extracting YouTube Music cookies into iOS Keychain.
public struct GoogleWebSignInSheet: View {
    let onComplete: () -> Void
    @Environment(\.dismiss) private var dismiss

    public init(onComplete: @escaping () -> Void) {
        self.onComplete = onComplete
    }

    public var body: some View {
        NavigationStack {
            #if canImport(UIKit)
            GoogleCookieWebView(onSignedIn: onComplete)
                .navigationTitle("Sign in to YouTube Music")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            #else
            Text("Web sign-in is available on iOS devices.")
            #endif
        }
    }
}

#if canImport(UIKit)
private struct GoogleCookieWebView: UIViewRepresentable {
    let onSignedIn: () -> Void

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://music.youtube.com/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onSignedIn: onSignedIn) }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onSignedIn: () -> Void
        init(onSignedIn: @escaping () -> Void) { self.onSignedIn = onSignedIn }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let host = webView.url?.host, host.contains("music.youtube.com") else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let relevant = cookies.filter { $0.domain.contains("youtube.com") || $0.domain.contains("google.com") }
                let cookieHeader = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                guard cookieHeader.contains("SAPISID=") || cookieHeader.contains("__Secure-3PAPISID=") else { return }
                Task {
                    await GoogleAuthManager.shared.saveSession(cookie: cookieHeader)
                    await MainActor.run { self.onSignedIn() }
                }
            }
        }
    }
}
#endif
