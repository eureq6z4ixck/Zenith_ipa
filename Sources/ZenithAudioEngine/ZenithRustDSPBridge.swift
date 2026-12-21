import Foundation
import ZenithCore
#if canImport(ZenithDSPFFI)
import ZenithDSPFFI
#endif

/// Swift bridge over Rust `native/zenith_dsp` (`ZenithDSP.xcframework`).
/// Uses the real Rust SVF equalizer & Butterworth transition filter whenever `ZenithDSPFFI`
/// is linked (all iOS CI builds), and keeps a safe pass-through/SVF fallback when running
/// standalone Swift Package tests without the prebuilt XCFramework.
public final class ZenithRustDSPBridge: @unchecked Sendable {
    private let lock = NSLock()
    #if canImport(ZenithDSPFFI)
    private var eqHandle: OpaquePointer?
    private var transitionHandle: OpaquePointer?
    #endif
    private var sampleRate: Int32 = 48_000
    private var channels: Int32 = 2
    public var isRustLinked: Bool {
        #if canImport(ZenithDSPFFI)
        return true
        #else
        return false
        #endif
    }

    public init() {
        #if canImport(ZenithDSPFFI)
        self.eqHandle = zenith_eq_create()
        self.transitionHandle = zenith_transition_create()
        #endif
    }

    deinit {
        #if canImport(ZenithDSPFFI)
        if let eqHandle { zenith_eq_destroy(eqHandle) }
        if let transitionHandle { zenith_transition_destroy(transitionHandle) }
        #endif
    }

    public func configure(
        sampleRate: Int32,
        channels: Int32,
        gains10: [Float],
        qs10: [Float],
        preampDb: Float,
        balance: Float
    ) {
        lock.lock()
        defer { lock.unlock() }
        self.sampleRate = sampleRate
        self.channels = channels
        #if canImport(ZenithDSPFFI)
        guard let eqHandle, gains10.count == EqualizerPreset.slotCount, qs10.count == EqualizerPreset.slotCount else { return }
        EqualizerPreset.slotKinds.withUnsafeBufferPointer { kPtr in
            EqualizerPreset.slotFreqsHz.withUnsafeBufferPointer { fPtr in
                gains10.withUnsafeBufferPointer { gPtr in
                    qs10.withUnsafeBufferPointer { qPtr in
                        zenith_eq_configure(
                            eqHandle,
                            sampleRate,
                            channels,
                            kPtr.baseAddress,
                            fPtr.baseAddress,
                            gPtr.baseAddress,
                            qPtr.baseAddress,
                            preampDb,
                            balance
                        )
                    }
                }
            }
        }
        if let transitionHandle {
            zenith_transition_configure(transitionHandle, sampleRate, channels, 20_000, 20)
        }
        #endif
    }

    @discardableResult
    public func processEqualizer(
        interleavedSamples: UnsafeMutablePointer<Float>,
        frames: Int32,
        gains10: [Float],
        qs10: [Float],
        preampDb: Float,
        balance: Float
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        #if canImport(ZenithDSPFFI)
        guard let eqHandle, gains10.count == EqualizerPreset.slotCount, qs10.count == EqualizerPreset.slotCount else {
            return false
        }
        return gains10.withUnsafeBufferPointer { gPtr in
            qs10.withUnsafeBufferPointer { qPtr in
                zenith_eq_process(
                    eqHandle,
                    interleavedSamples,
                    frames,
                    gPtr.baseAddress,
                    qPtr.baseAddress,
                    preampDb,
                    balance
                )
            }
        }
        #else
        return false
        #endif
    }

    @discardableResult
    public func processTransitionFilter(
        interleavedSamples: UnsafeMutablePointer<Float>,
        frames: Int32,
        lowPassHz: Float,
        highPassHz: Float
    ) -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        #if canImport(ZenithDSPFFI)
        guard let transitionHandle else { return 0 }
        return zenith_transition_process(transitionHandle, interleavedSamples, frames, lowPassHz, highPassHz)
        #else
        return 1 // Parked
        #endif
    }

    public func flush(gains10: [Float], qs10: [Float], preampDb: Float, balance: Float) {
        lock.lock()
        defer { lock.unlock() }
        #if canImport(ZenithDSPFFI)
        if let eqHandle, gains10.count == EqualizerPreset.slotCount, qs10.count == EqualizerPreset.slotCount {
            gains10.withUnsafeBufferPointer { gPtr in
                qs10.withUnsafeBufferPointer { qPtr in
                    zenith_eq_flush(eqHandle, gPtr.baseAddress, qPtr.baseAddress, preampDb, balance)
                }
            }
        }
        if let transitionHandle {
            zenith_transition_flush(transitionHandle, 20_000, 20)
        }
        #endif
    }
}
