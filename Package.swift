// swift-tools-version: 6.0
import PackageDescription
import Foundation

let hasRustXCFramework = FileManager.default.fileExists(
    atPath: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Build/ZenithDSP.xcframework")
        .path
)

var audioEngineDependencies: [Target.Dependency] = [
    "ZenithCore",
    "ZenithInnerTube",
    "ZenithLyrics",
    "ZenithNativeCPP",
]
if hasRustXCFramework {
    audioEngineDependencies.append("ZenithDSPFFI")
}

var extraTargets: [Target] = []
if hasRustXCFramework {
    extraTargets.append(
        .binaryTarget(
            name: "ZenithDSPFFI",
            path: "Build/ZenithDSP.xcframework"
        )
    )
}

let package = Package(
    name: "Zenith",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "ZenithCore", targets: ["ZenithCore"]),
        .library(name: "ZenithInnerTube", targets: ["ZenithInnerTube"]),
        .library(name: "ZenithLyrics", targets: ["ZenithLyrics"]),
        .library(name: "ZenithAudioEngine", targets: ["ZenithAudioEngine"]),
        .library(name: "ZenithUI", targets: ["ZenithUI"]),
    ],
    targets: [
        // C++17 Whole-Track Automix Analyzer + Signalsmith LoopMix Renderer
        .target(
            name: "ZenithNativeCPP",
            path: "native",
            exclude: [
                "zenith_dsp",
                "third_party/README.md",
                "third_party/signalsmith-linear/LICENSE.txt",
                "third_party/signalsmith-stretch/LICENSE.txt",
            ],
            sources: [
                "analyzer/audio_analysis.cpp",
                "analyzer/mel_spectrogram.cpp",
                "analyzer/resampler.cpp",
                "analyzer/tempo_analysis.cpp",
                "analyzer/vocal_spectrogram.cpp",
                "loopmix/loop_mix_renderer.cpp",
                "ios_bridge/zenith_native_bridge.cpp",
            ],
            publicHeadersPath: "ios_bridge/include",
            cxxSettings: [
                .headerSearchPath("."),
                .headerSearchPath("analyzer"),
                .headerSearchPath("loopmix"),
                .headerSearchPath("third_party"),
                .headerSearchPath("third_party/signalsmith-linear"),
                .unsafeFlags(["-O3", "-fno-fast-math"]),
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
            ]
        ),

        .target(
            name: "ZenithCore",
            path: "Sources/ZenithCore"
        ),
        .target(
            name: "ZenithInnerTube",
            dependencies: ["ZenithCore"],
            path: "Sources/ZenithInnerTube"
        ),
        .target(
            name: "ZenithLyrics",
            dependencies: ["ZenithCore"],
            path: "Sources/ZenithLyrics"
        ),
        .target(
            name: "ZenithAudioEngine",
            dependencies: audioEngineDependencies,
            path: "Sources/ZenithAudioEngine"
        ),
        .target(
            name: "ZenithUI",
            dependencies: [
                "ZenithCore",
                "ZenithInnerTube",
                "ZenithLyrics",
                "ZenithAudioEngine",
            ],
            path: "Sources/ZenithUI",
            resources: [
                .process("Shaders/RocklyFlow.metal"),
            ]
        ),

        // Unit Tests
        .testTarget(
            name: "ZenithCoreTests",
            dependencies: ["ZenithCore"],
            path: "Tests/ZenithCoreTests"
        ),
        .testTarget(
            name: "ZenithInnerTubeTests",
            dependencies: ["ZenithInnerTube", "ZenithCore"],
            path: "Tests/ZenithInnerTubeTests"
        ),
        .testTarget(
            name: "ZenithLyricsTests",
            dependencies: ["ZenithLyrics"],
            path: "Tests/ZenithLyricsTests"
        ),
        .testTarget(
            name: "ZenithAudioEngineTests",
            dependencies: ["ZenithAudioEngine", "ZenithCore"],
            path: "Tests/ZenithAudioEngineTests"
        ),
    ] + extraTargets,
    swiftLanguageModes: [.v5],
    cxxLanguageStandard: .cxx17
)
