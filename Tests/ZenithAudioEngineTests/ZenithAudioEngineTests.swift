import XCTest
@testable import ZenithAudioEngine
@testable import ZenithCore

final class ZenithAudioEngineTests: XCTestCase {

    func testSmartAudioRouterRoutesDolbyAtmosToPassthrough() throws {
        let atmosStream = AudioStreamInfo(
            url: try XCTUnwrap(URL(string: "https://cdn.example.com/song_atmos.m4a")),
            mimeType: "audio/mp4",
            format: StreamFormat(codec: "eac3-joc", sampleRateHz: 48_000, channels: 6, hasJOCMetadata: true)
        )
        XCTAssertEqual(
            CodecDetector.decideRoute(stream: atmosStream, atmosMode: .automatic, isSpatialRouteAvailable: true),
            .dolbyAtmosPassthrough
        )
        XCTAssertEqual(
            CodecDetector.decideRoute(stream: atmosStream, atmosMode: .off, isSpatialRouteAvailable: true),
            .pcmDualDeckDSP
        )

        let flacStream = AudioStreamInfo(
            url: try XCTUnwrap(URL(string: "https://cdn.example.com/song.flac")),
            mimeType: "audio/flac",
            format: StreamFormat(codec: "flac", sampleRateHz: 96_000, bitDepth: 24, channels: 2)
        )
        XCTAssertEqual(
            CodecDetector.decideRoute(stream: flacStream, atmosMode: .alwaysOn, isSpatialRouteAvailable: true),
            .pcmDualDeckDSP
        )
    }

    func testTransitionPlannerBeatMatchAndAtmosBoundary() {
        let a = TrackAnalysisData(
            trackId: "a", duration: 200, bpm: 120, beatInterval: 0.5, firstBeat: 0.2,
            beatConfidence: 0.9, musicalKey: "Am", keyConfidence: 0.8,
            mixInTime: 8, mixOutTime: 185, introEndTime: 16, outroStartTime: 176,
            loudnessLUFS: -12, peakDBFS: -0.5, dynamicRangeDB: 8, vocalProbability: 0.3
        )
        let b = TrackAnalysisData(
            trackId: "b", duration: 190, bpm: 124, beatInterval: 0.4838, firstBeat: 0.1,
            beatConfidence: 0.9, musicalKey: "C", keyConfidence: 0.8,
            mixInTime: 6, mixOutTime: 175, introEndTime: 12, outroStartTime: 165,
            loudnessLUFS: -11, peakDBFS: -0.4, dynamicRangeDB: 7, vocalProbability: 0.2
        )

        let mixPlan = TransitionPlanner.plan(outgoing: a, incoming: b, automixEnabled: true, crossfadeSeconds: 4, isAtmosBoundary: false)
        XCTAssertEqual(mixPlan.mode, .beatMatchLoopMix)
        XCTAssertGreaterThan(mixPlan.tempoRatio, 1.0)

        let atmosPlan = TransitionPlanner.plan(outgoing: a, incoming: b, automixEnabled: true, crossfadeSeconds: 4, isAtmosBoundary: true)
        XCTAssertEqual(atmosPlan.mode, .gapless)
        XCTAssertEqual(atmosPlan.tempoRatio, 1.0)
    }
}
