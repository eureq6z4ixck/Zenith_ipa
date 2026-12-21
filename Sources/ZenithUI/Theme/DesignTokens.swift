import SwiftUI
import ZenithCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Color Hex Helper

public extension Color {
    init(zenithHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (43, 140, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    static let zenithBackground = Color.black
    static let zenithSurface = Color(white: 0.08)
    static let zenithSecondaryText = Color.white.opacity(0.65)
    static let zenithGlassEdge = Color.white.opacity(0.18)
    static let zenithHairline = Color.white.opacity(0.10)
}

public extension ZenithAccentColor {
    var color: Color { Color(zenithHex: hex) }
}

// MARK: - Design Metrics (Consistent Across Zenith iOS)

public enum ZenithMetrics {
    public static let pageGutter: CGFloat = 18
    public static let barGutter: CGFloat = 12
    public static let cardRadiusLarge: CGFloat = 24
    public static let cardRadiusMedium: CGFloat = 18
    public static let thumbRadius: CGFloat = 10
    public static let miniPlayerHeight: CGFloat = 58
    public static let tabBarHeight: CGFloat = 60
}

// MARK: - iOS 26 Native Liquid Glass Wrapper (Safe on Xcode 16 & Xcode 26)

public struct ZenithGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let enabled: Bool
    let frostedOnly: Bool
    let interactive: Bool
    let tint: Color?

    public func body(content: Content) -> some View {
        if !enabled {
            content
                .background(shape.fill(Color(white: 0.12).opacity(0.92)))
                .overlay(shape.strokeBorder(Color.zenithGlassEdge.opacity(0.6), lineWidth: 0.8))
        } else if frostedOnly {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.zenithGlassEdge, lineWidth: 0.8))
        } else {
            #if ZENITH_IOS26_SDK
            if #available(iOS 26.0, macOS 26.0, *) {
                let glass: Glass = {
                    var g = Glass.regular
                    if let tint { g = g.tint(tint) }
                    if interactive { g = g.interactive() }
                    return g
                }()
                content.glassEffect(glass, in: shape)
            } else {
                legacyGlass(content: content)
            }
            #else
            legacyGlass(content: content)
            #endif
        }
    }

    @ViewBuilder
    private func legacyGlass(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint {
                        shape.fill(tint.opacity(0.18))
                    } else {
                        shape.fill(Color.white.opacity(0.05))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.06), Color.white.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
            .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 8)
    }
}

public extension View {
    func zenithGlass<S: InsettableShape>(
        in shape: S,
        settings: AppSettings? = nil,
        interactive: Bool = true,
        tint: Color? = nil
    ) -> some View {
        let enabled = settings.map { $0.liquidGlassEnabled && !$0.reduceDynamicBlur } ?? true
        let frosted = settings?.frostedGlassMode ?? false
        return modifier(ZenithGlassModifier(
            shape: shape,
            enabled: enabled,
            frostedOnly: frosted,
            interactive: interactive,
            tint: tint
        ))
    }

    @ViewBuilder
    func zenithNoAutocap() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    @ViewBuilder
    func zenithCharactersAutocap() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.characters)
        #else
        self
        #endif
    }

    @ViewBuilder
    func zenithHideNavigationBar() -> some View {
        #if os(iOS)
        self.navigationBarHidden(true)
        #else
        self
        #endif
    }
}

/// Wrapper around iOS 26 `GlassEffectContainer` with zero-overhead fallback on older SDKs.
public struct ZenithGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        #if ZENITH_IOS26_SDK
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

// MARK: - Artwork Dominant Palette Extractor

public actor ArtworkPaletteExtractor {
    public static let shared = ArtworkPaletteExtractor()
    private var cache: [URL: [Color]] = [:]

    public func palette(for url: URL?) async -> [Color] {
        let fallback: [Color] = [
            Color(zenithHex: "#14242E"),
            Color(zenithHex: "#203A43"),
            Color(zenithHex: "#0F2027"),
            Color(zenithHex: "#2C5364"),
        ]
        guard let url else { return fallback }
        if let cached = cache[url] { return cached }
        #if canImport(UIKit)
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data),
              let cg = image.cgImage else {
            return fallback
        }
        let sampled = Self.sampleQuadrants(cgImage: cg)
        cache[url] = sampled
        return sampled
        #else
        return fallback
        #endif
    }

    #if canImport(UIKit)
    private static func sampleQuadrants(cgImage: CGImage) -> [Color] {
        let width = 8
        let height = 8
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &raw,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return [Color(zenithHex: "#14242E"), Color(zenithHex: "#203A43"), Color.black, Color(zenithHex: "#2C5364")]
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func avgColor(xRange: Range<Int>, yRange: Range<Int>) -> Color {
            var rSum = 0.0, gSum = 0.0, bSum = 0.0, count = 0.0
            for y in yRange {
                for x in xRange {
                    let i = (y * width + x) * 4
                    rSum += Double(raw[i]) / 255.0
                    gSum += Double(raw[i + 1]) / 255.0
                    bSum += Double(raw[i + 2]) / 255.0
                    count += 1.0
                }
            }
            // Darken slightly for crisp white typography readability
            return Color(
                red: (rSum / count) * 0.72,
                green: (gSum / count) * 0.72,
                blue: (bSum / count) * 0.72
            )
        }

        return [
            avgColor(xRange: 0..<4, yRange: 0..<4),
            avgColor(xRange: 4..<8, yRange: 0..<4),
            avgColor(xRange: 0..<4, yRange: 4..<8),
            avgColor(xRange: 4..<8, yRange: 4..<8),
        ]
    }
    #endif
}
