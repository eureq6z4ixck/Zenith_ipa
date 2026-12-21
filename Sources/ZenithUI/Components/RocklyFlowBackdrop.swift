import SwiftUI
import ZenithCore

/// Animated Apple Music / Rockly Flow blurred artwork backdrop built with SwiftUI `MeshGradient`
/// (replaces Zenith Android's closed-source `private/applemusicblur` module).
public struct RocklyFlowBackdrop: View {
    let artworkURL: URL?
    let settings: AppSettings
    @State private var colors: [Color] = [
        Color(zenithHex: "#14242E"),
        Color(zenithHex: "#203A43"),
        Color(zenithHex: "#0F2027"),
        Color(zenithHex: "#2C5364"),
    ]

    public init(artworkURL: URL?, settings: AppSettings) {
        self.artworkURL = artworkURL
        self.settings = settings
    }

    public var body: some View {
        Group {
            if settings.reduceDynamicBlur {
                LinearGradient(
                    colors: [colors[0].opacity(0.95), Color.black],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else if settings.reduceAnimation || !settings.rocklyFlowSwirlEnabled {
                staticMesh(phase: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    staticMesh(phase: t)
                }
            }
        }
        .ignoresSafeArea()
        .task(id: artworkURL) {
            let extracted = await ArtworkPaletteExtractor.shared.palette(for: artworkURL)
            withAnimation(.easeInOut(duration: 0.75)) {
                self.colors = extracted
            }
        }
    }

    @ViewBuilder
    private func staticMesh(phase: Double) -> some View {
        let sx = Float(sin(phase * 0.25) * 0.14)
        let sy = Float(cos(phase * 0.21) * 0.12)
        let meshColors: [Color] = [
            colors[0], colors[1], colors[0].opacity(0.9),
            colors[2], colors[3], colors[1].opacity(0.85),
            Color.black, colors[2].opacity(0.8), Color.black,
        ]
        ZStack {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.5, 0.0), SIMD2<Float>(1.0, 0.0),
                    SIMD2<Float>(0.0, 0.45 + sy * 0.4), SIMD2<Float>(0.5 + sx, 0.5 + sy), SIMD2<Float>(1.0, 0.55 - sy * 0.4),
                    SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.5, 1.0), SIMD2<Float>(1.0, 1.0),
                ],
                colors: meshColors
            )
            Color.black.opacity(0.26)
        }
    }
}

/// Reusable async album/track artwork view with smooth squircle placeholder.
public struct ZenithArtworkView: View {
    let url: URL?
    let cornerRadius: CGFloat
    var contentMode: ContentMode = .fill

    public init(url: URL?, cornerRadius: CGFloat = ZenithMetrics.thumbRadius, contentMode: ContentMode = .fill) {
        self.url = url
        self.cornerRadius = cornerRadius
        self.contentMode = contentMode
    }

    public var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            default:
                ZStack {
                    LinearGradient(
                        colors: [Color(white: 0.18), Color(white: 0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .foregroundStyle(.white.opacity(0.35))
                        .font(.title3)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Tappable audio quality pill (`Dolby Atmos`, `〰 Hi-Res Lossless`, `〰 Lossless`, `Opus 256`).
public struct QualityBadgeChip: View {
    let tier: AudioQualityTier
    let action: (() -> Void)?

    public init(tier: AudioQualityTier, action: (() -> Void)? = nil) {
        self.tier = tier
        self.action = action
    }

    public var body: some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 5) {
                if tier == .dolbyAtmos {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.caption2.weight(.semibold))
                    Text("Dolby Atmos")
                } else if tier.isLosslessOrBetter {
                    Image(systemName: "waveform")
                        .font(.caption2.weight(.bold))
                    Text(tier.rawValue)
                } else if tier == .highOpus256 {
                    Image(systemName: "sparkles")
                        .font(.caption2)
                    Text("Opus 256")
                } else {
                    Image(systemName: "waveform.path")
                        .font(.caption2)
                    Text("AAC")
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
    }
}
