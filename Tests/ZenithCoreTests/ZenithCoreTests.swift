import XCTest
@testable import ZenithCore

final class ZenithCoreTests: XCTestCase {

    func testStreamFormatQualityTiersAndAtmosDetection() {
        let atmos = StreamFormat(codec: "ec-3", kbps: 768, sampleRateHz: 48_000, channels: 6, hasJOCMetadata: true)
        XCTAssertTrue(atmos.isDolbyAtmos)
        XCTAssertFalse(atmos.isLossless)
        XCTAssertEqual(atmos.qualityTier, .dolbyAtmos)
        XCTAssertTrue(atmos.qualityTier.isProtectedFromCacheEviction)

        let hiRes = StreamFormat(codec: "flac", sampleRateHz: 96_000, bitDepth: 24, channels: 2)
        XCTAssertTrue(hiRes.isLossless)
        XCTAssertEqual(hiRes.qualityTier, .hiResLossless)
        XCTAssertTrue(hiRes.qualityTier.isProtectedFromCacheEviction)

        let cd = StreamFormat(codec: "alac", sampleRateHz: 44_100, bitDepth: 16, channels: 2)
        XCTAssertEqual(cd.qualityTier, .lossless)

        let opus256 = StreamFormat(codec: "opus", kbps: 256, sampleRateHz: 48_000, channels: 2)
        XCTAssertEqual(opus256.qualityTier, .highOpus256)
        XCTAssertFalse(opus256.qualityTier.isProtectedFromCacheEviction)
    }

    func testEqualizerPresetMatchingAndPreamp() {
        XCTAssertEqual(EqualizerPreset.matching(bandsDb: EqualizerPreset.bassBoost.bandsDb), .bassBoost)
        XCTAssertEqual(EqualizerPreset.matching(bandsDb: [1, 2, 3, 4, 5, 6, 7]), .custom)
        let gains = [6, 4, 1.5, 0, 0, 0, 0, 0, 0, 0].map(Float.init)
        let qs = Array(repeating: Float(1.0), count: 10)
        let preamp = EqualizerPreset.preampFor(gains10: gains, qs10: qs)
        XCTAssertLessThan(preamp, 0)
    }

    func testAppleCatalogueKeyNormalization() {
        XCTAssertEqual(AppleCatalogueClient.matchKey("KR$NA"), "krsna")
        XCTAssertEqual(AppleCatalogueClient.titleKey("Song Title (feat. X) - Single"), "songtitle")
        XCTAssertNil(AppleCatalogueClient.titleKey("War"))
    }
}
