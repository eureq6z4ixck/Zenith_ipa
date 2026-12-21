import Foundation
import ZenithCore
#if canImport(ZenithNativeCPP)
import ZenithNativeCPP
#endif

public struct TransitionPlan: Sendable, Equatable {
    public enum Mode: String, Sendable {
        case gapless
        case crossfade
        case beatMatchLoopMix
    }

    public let mode: Mode
    public let durationSeconds: Double
    public let outgoingCueSeconds: Double
    public let incomingCueSeconds: Double
    public let tempoRatio: Double
    public let reason: String

    public init(
        mode: Mode,
        durationSeconds: Double,
        outgoingCueSeconds: Double,
        incomingCueSeconds: Double,
        tempoRatio: Double,
        reason: String
    ) {
        self.mode = mode
        self.durationSeconds = durationSeconds
        self.outgoingCueSeconds = outgoingCueSeconds
        self.incomingCueSeconds = incomingCueSeconds
        self.tempoRatio = tempoRatio
        self.reason = reason
    }
}

/// Computes beat-matched transition plans and bridges C++ `native/analyzer` + `native/loopmix`.
public enum TransitionPlanner {

    public static func plan(
        outgoing: TrackAnalysisData?,
        incoming: TrackAnalysisData?,
        automixEnabled: Bool,
        crossfadeSeconds: Double,
        isAtmosBoundary: Bool
    ) -> TransitionPlan {
        // Dolby Atmos passthrough tracks never undergo tempo-stretching or DSP loop-mixing.
        if isAtmosBoundary {
            return TransitionPlan(
                mode: .gapless,
                durationSeconds: 0.0,
                outgoingCueSeconds: outgoing?.duration ?? 0,
                incomingCueSeconds: 0,
                tempoRatio: 1.0,
                reason: "Dolby Atmos passthrough boundary"
            )
        }

        guard automixEnabled,
              let outA = outgoing,
              let inA = incoming,
              outA.bpm > 40, inA.bpm > 40,
              outA.beatConfidence >= 0.35, inA.beatConfidence >= 0.35 else {
            let cf = min(max(crossfadeSeconds, 0), 12)
            return TransitionPlan(
                mode: cf > 0.1 ? .crossfade : .gapless,
                durationSeconds: cf,
                outgoingCueSeconds: max(0, (outgoing?.mixOutTime ?? outgoing?.duration ?? 0) - cf),
                incomingCueSeconds: incoming?.mixInTime ?? 0,
                tempoRatio: 1.0,
                reason: automixEnabled ? "Low tempo confidence fallback" : "Manual crossfade"
            )
        }

        // Check direct or half/double-time BPM compatibility within ±12%
        let ratioCandidates = [inA.bpm / outA.bpm, (inA.bpm * 2) / outA.bpm, inA.bpm / (outA.bpm * 2)]
        let bestRatio = ratioCandidates.min { abs($0 - 1.0) < abs($1 - 1.0) } ?? 1.0
        if abs(bestRatio - 1.0) <= 0.12 {
            // 16-beat phrase mix window clamped to 4...12s
            let barSeconds = outA.beatInterval * 4.0
            let window = min(max(barSeconds * 4.0, 4.0), 12.0)
            return TransitionPlan(
                mode: .beatMatchLoopMix,
                durationSeconds: window,
                outgoingCueSeconds: max(0, outA.mixOutTime - window),
                incomingCueSeconds: inA.mixInTime,
                tempoRatio: bestRatio,
                reason: String(format: "Beat-matched %.0f → %.0f BPM (ratio %.2f)", outA.bpm, inA.bpm, bestRatio)
            )
        }

        let cf = min(max(crossfadeSeconds > 0 ? crossfadeSeconds : 6.0, 3.0), 10.0)
        return TransitionPlan(
            mode: .crossfade,
            durationSeconds: cf,
            outgoingCueSeconds: max(0, outA.mixOutTime - cf),
            incomingCueSeconds: inA.mixInTime,
            tempoRatio: 1.0,
            reason: String(format: "Tempo gap %.0f vs %.0f BPM", outA.bpm, inA.bpm)
        )
    }
}

public actor ZenithAutomixAnalyzer {
    public static let shared = ZenithAutomixAnalyzer()

    public init() {}

    public func analyzeMonoPCM(
        trackId: String,
        samples: [Float],
        sampleRate: Double
    ) -> TrackAnalysisData? {
        #if canImport(ZenithNativeCPP)
        guard !samples.isEmpty, sampleRate > 0 else { return nil }
        var summary = ZenithAnalysisSummary()
        let maxBeats = 2048
        var beats = [Double](repeating: 0, count: maxBeats)
        var downbeats = [Double](repeating: 0, count: maxBeats / 2)
        let ok = samples.withUnsafeBufferPointer { sPtr in
            beats.withUnsafeMutableBufferPointer { bPtr in
                downbeats.withUnsafeMutableBufferPointer { dPtr in
                    zenith_analyze_track(
                        sPtr.baseAddress,
                        sPtr.count,
                        sampleRate,
                        &summary,
                        bPtr.baseAddress,
                        bPtr.count,
                        dPtr.baseAddress,
                        dPtr.count
                    )
                }
            }
        }
        guard ok else { return nil }
        let keyString = withUnsafePointer(to: &summary.key) {
            $0.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) }
        }
        let actualBeats = Array(beats.prefix(min(summary.beat_count, maxBeats)))
        let actualDownbeats = Array(downbeats.prefix(min(summary.downbeat_count, maxBeats / 2)))
        return TrackAnalysisData(
            trackId: trackId,
            duration: summary.duration,
            bpm: summary.bpm,
            beatInterval: summary.beat_interval,
            firstBeat: summary.first_beat,
            beatConfidence: summary.beat_confidence,
            musicalKey: keyString,
            keyConfidence: summary.key_confidence,
            mixInTime: summary.mix_in_time,
            mixOutTime: summary.mix_out_time,
            introEndTime: summary.intro_end_time,
            outroStartTime: summary.outro_start_time,
            loudnessLUFS: summary.loudness_lufs,
            peakDBFS: summary.peak_dbfs,
            dynamicRangeDB: summary.dynamic_range_db,
            vocalProbability: summary.vocal_probability,
            beats: actualBeats,
            downbeats: actualDownbeats
        )
        #else
        return nil
        #endif
    }
}
