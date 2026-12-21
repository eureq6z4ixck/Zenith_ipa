import AVFoundation
import CoreMedia
import Foundation
import ZenithCore

public enum EngineRouteDecision: String, Sendable {
    case dolbyAtmosPassthrough = "AVQueuePlayer (Dolby Atmos Passthrough)"
    case pcmDualDeckDSP = "AVAudioEngine + Rust DSP (Stereo/Hi-Res)"
}

/// Inspects stream metadata and AVAsset format descriptions to detect Dolby Atmos (`ec-3` JOC),
/// Hi-Res Lossless (FLAC/ALAC), and Stereo formats, and decides the optimal iOS audio engine path.
public enum CodecDetector {

    public static func decideRoute(
        stream: AudioStreamInfo,
        atmosMode: DolbyAtmosMode,
        isSpatialRouteAvailable: Bool
    ) -> EngineRouteDecision {
        guard stream.format.isDolbyAtmos else {
            return .pcmDualDeckDSP
        }
        switch atmosMode {
        case .alwaysOn:
            return .dolbyAtmosPassthrough
        case .automatic:
            return isSpatialRouteAvailable ? .dolbyAtmosPassthrough : .pcmDualDeckDSP
        case .off:
            return .pcmDualDeckDSP
        }
    }

    public static func inspectAsset(url: URL, headers: [String: String] = [:]) async -> StreamFormat? {
        let options: [String: Any] = headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: options)
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              let audioTrack = tracks.first,
              let descriptions = try? await audioTrack.load(.formatDescriptions),
              let cmDesc = descriptions.first else {
            return nil
        }

        let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(cmDesc)
        guard let asbd = asbdPtr?.pointee else { return nil }
        let formatID = asbd.mFormatID
        let sampleRate = Int(asbd.mSampleRate)
        let channels = Int(asbd.mChannelsPerFrame)
        let bitDepth: Int? = asbd.mBitsPerChannel > 0 ? Int(asbd.mBitsPerChannel) : nil

        let codec: String
        var hasJOC = false
        switch formatID {
        case kAudioFormatEnhancedAC3:
            codec = "ec-3"
            if let ext = CMFormatDescriptionGetExtensions(cmDesc) as? [String: Any] {
                let extText = String(describing: ext).lowercased()
                hasJOC = extText.contains("joc") || extText.contains("atmos") || channels >= 6
            } else {
                hasJOC = channels >= 6
            }
        case kAudioFormatFLAC:
            codec = "flac"
        case kAudioFormatAppleLossless:
            codec = "alac"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2:
            codec = "aac"
        case kAudioFormatOpus:
            codec = "opus"
        case kAudioFormatMPEGLayer3:
            codec = "mp3"
        case kAudioFormatLinearPCM:
            codec = "wav"
        default:
            codec = "aac"
        }

        return StreamFormat(
            codec: hasJOC ? "eac3-joc" : codec,
            sampleRateHz: sampleRate > 0 ? sampleRate : nil,
            bitDepth: bitDepth,
            channels: channels > 0 ? channels : nil,
            hasJOCMetadata: hasJOC
        )
    }

    public static func isSpatialCapableOutputConnected() -> Bool {
        #if os(iOS)
        let route = AVAudioSession.sharedInstance().currentRoute
        guard let output = route.outputs.first else { return true }
        switch output.portType {
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .builtInSpeaker, .headphones, .usbAudio, .airPlay, .HDMI:
            return true
        default:
            return true
        }
        #else
        return true
        #endif
    }

    public static func currentOutputSummary() -> (name: String, sampleRate: Double) {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        let name = session.currentRoute.outputs.first?.portName ?? "Speaker"
        return (name, session.sampleRate)
        #else
        return ("System Output", 48_000)
        #endif
    }
}
