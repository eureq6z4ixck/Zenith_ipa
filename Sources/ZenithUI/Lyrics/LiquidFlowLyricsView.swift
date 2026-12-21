import SwiftUI
import ZenithAudioEngine
import ZenithCore
import ZenithLyrics

/// Zenith MOTION / LiquidFlow word-by-word synced lyrics view.
/// Past lines softly blur and fade; active words sweep smoothly from 45% to crisp white;
/// includes floating dark glass popup for Romanization, AI translation, provider switch & offset.
public struct LiquidFlowLyricsView: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    let onDismissLyrics: () -> Void

    @State private var showOptionsPopup = false
    @State private var showProviderSheet = false
    @State private var showOffsetSheet = false

    public init(
        coordinator: PlaybackCoordinator,
        settings: AppSettings,
        onDismissLyrics: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.onDismissLyrics = onDismissLyrics
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Compact Track Header
                if let track = coordinator.currentTrack {
                    HStack(spacing: 12) {
                        ZenithArtworkView(url: track.artworkURL, cornerRadius: 8)
                            .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track.artistName)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        Spacer()
                        Button(action: onDismissLyrics) {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 32, height: 32)
                                .zenithGlass(in: Circle(), settings: settings)
                        }
                    }
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                }

                // Scrolling Synced Lyrics
                if let lyrics = coordinator.currentLyrics, !lyrics.lines.isEmpty {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
                        let posMs = coordinator.currentPositionMs
                        let activeIdx = lyrics.activeLineIndex(at: posMs) ?? 0
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                LazyVStack(alignment: .leading, spacing: 22) {
                                    Color.clear.frame(height: 60)
                                    ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { idx, line in
                                        let distance = idx - activeIdx
                                        let isActive = (idx == activeIdx)
                                        let isPast = (distance < 0)
                                        LyricLineRow(
                                            line: line,
                                            isActive: isActive,
                                            isPast: isPast,
                                            blurRadius: settings.reduceDynamicBlur ? 0 : (isActive ? 0 : min(3.0, Double(abs(distance)) * 0.7)),
                                            positionMs: posMs,
                                            showRomanized: settings.romanizeLyrics
                                        )
                                        .id(idx)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            coordinator.seek(to: Double(line.startMs) / 1000.0)
                                        }
                                    }
                                    Color.clear.frame(height: 180)
                                }
                                .padding(.horizontal, ZenithMetrics.pageGutter)
                            }
                            .onChange(of: activeIdx) { _, newIdx in
                                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                                    proxy.scrollTo(newIdx, anchor: UnitPoint(x: 0.5, y: 0.32))
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "quote.bubble")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.4))
                        Text("No synced lyrics available yet")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.75))
                        Button("Try Another Provider") {
                            showProviderSheet = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .zenithGlass(in: Capsule(), settings: settings)
                        Spacer()
                    }
                }

                // Bottom Lyrics Utility Row (Globe provider + Translate A/文)
                HStack {
                    Button {
                        showProviderSheet = true
                    } label: {
                        Image(systemName: "globe")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                    Spacer()
                    if let name = coordinator.currentLyrics?.providerName {
                        Text(name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                            showOptionsPopup.toggle()
                        }
                    } label: {
                        Text("A/文")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.bottom, 12)
            }

            // Floating Dark Liquid Glass Options Popup (matches Zenith screenshot-2.jpg)
            if showOptionsPopup {
                Color.black.opacity(0.01)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.2)) { showOptionsPopup = false }
                    }
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                settings.romanizeLyrics.toggle()
                                coordinator.refreshLyrics()
                                showOptionsPopup = false
                            } label: {
                                HStack(spacing: 12) {
                                    Text("A/Z").font(.subheadline.weight(.bold))
                                    Text(settings.romanizeLyrics ? "Hide Romanization" : "Romanize lyrics")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    if settings.romanizeLyrics {
                                        Image(systemName: "checkmark").font(.caption.weight(.bold))
                                    }
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                            }
                            Divider().background(Color.zenithHairline)
                            Button {
                                showOptionsPopup = false
                                showProviderSheet = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.left.arrow.right")
                                    Text(coordinator.currentLyrics?.providerName ?? "Switch provider")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                            }
                            Divider().background(Color.zenithHairline)
                            Button {
                                showOptionsPopup = false
                                showOffsetSheet = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "timer")
                                    Text("Timing offset (\(settings.globalLyricsOffsetMs) ms)")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                            }
                        }
                        .frame(width: 240)
                        .zenithGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), settings: settings)
                        .padding(.trailing, ZenithMetrics.pageGutter)
                        .padding(.bottom, 64)
                    }
                }
                .transition(.scale(scale: 0.88, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showProviderSheet) {
            LyricsProviderPickerSheet(coordinator: coordinator, settings: settings)
                .presentationDetents([.medium])
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showOffsetSheet) {
            LyricsTimingOffsetSheet(settings: settings)
                .presentationDetents([.height(230)])
                .presentationBackground(.ultraThinMaterial)
        }
    }
}

private struct LyricLineRow: View {
    let line: LyricLine
    let isActive: Bool
    let isPast: Bool
    let blurRadius: Double
    let positionMs: Int64
    let showRomanized: Bool

    var body: some View {
        VStack(alignment: line.alignment == .trailing ? .trailing : .leading, spacing: 6) {
            if line.isInstrumentalGap {
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(Color.white.opacity(isActive ? 0.9 : 0.35))
                            .frame(width: isActive ? 10 : 7, height: isActive ? 10 : 7)
                    }
                }
                .padding(.vertical, 8)
            } else if isActive && !line.words.isEmpty {
                // LiquidFlow Word-by-Word sweep
                Text(buildAttributedActiveWords())
                    .font(.system(size: 30, weight: .bold))
                    .lineSpacing(4)
            } else {
                Text(line.text)
                    .font(.system(size: isActive ? 30 : 27, weight: .bold))
                    .foregroundStyle(.white.opacity(isActive ? 1.0 : (isPast ? 0.34 : 0.48)))
                    .lineSpacing(4)
            }

            if showRomanized, let roman = line.romanizedText, !roman.isEmpty {
                Text(roman)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white.opacity(isActive ? 0.78 : 0.32))
            }
            if let translated = line.translatedText, !translated.isEmpty {
                Text(translated)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white.opacity(isActive ? 0.85 : 0.36))
            }
        }
        .frame(maxWidth: .infinity, alignment: line.alignment == .trailing ? .trailing : .leading)
        .scaleEffect(isActive ? 1.0 : 0.96, anchor: line.alignment == .trailing ? .trailing : .leading)
        .blur(radius: blurRadius)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: isActive)
    }

    private func buildAttributedActiveWords() -> AttributedString {
        var result = AttributedString()
        for (i, word) in line.words.enumerated() {
            var attr = AttributedString(word.text + (i + 1 < line.words.count ? " " : ""))
            let prog = word.progress(at: positionMs)
            attr.foregroundColor = .white.opacity(0.42 + 0.58 * prog)
            result.append(attr)
        }
        return result
    }
}

private struct LyricsProviderPickerSheet: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(LyricsProviderHub.allProviders, id: \.self) { provider in
                Button {
                    settings.preferredLyricsProvider = provider
                    coordinator.refreshLyrics(provider: provider)
                    dismiss()
                } label: {
                    HStack {
                        Text(provider)
                            .foregroundStyle(.primary)
                        Spacer()
                        if settings.preferredLyricsProvider == provider {
                            Image(systemName: "checkmark")
                                .foregroundStyle(settings.accentColorChoice.color)
                        }
                    }
                }
            }
            .navigationTitle("Lyrics Provider")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct LyricsTimingOffsetSheet: View {
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Text("Lyrics Timing Offset")
                .font(.headline)
            Text("\(settings.globalLyricsOffsetMs) ms")
                .font(.title2.monospacedDigit().weight(.bold))
            Slider(
                value: Binding(
                    get: { Double(settings.globalLyricsOffsetMs) },
                    set: { settings.globalLyricsOffsetMs = Int($0) }
                ),
                in: -2000...2000,
                step: 50
            )
            .padding(.horizontal)
            HStack(spacing: 16) {
                Button("Reset") { settings.globalLyricsOffsetMs = 0 }
                    .buttonStyle(.bordered)
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}
