import XCTest
@testable import ZenithInnerTube

final class ZenithInnerTubeTests: XCTestCase {

    func testSapisidHashFormat() {
        let hash = GoogleAuthManager.makeSapisidHash(
            sapisid: "TEST_SAPISID",
            origin: "https://music.youtube.com",
            timestamp: 1_700_000_000
        )
        XCTAssertTrue(hash.hasPrefix("SAPISIDHASH 1700000000_"))
        let parts = hash.split(separator: "_")
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[1].count, 40) // SHA-1 hex digest length
    }

    func testPlayerClientDetectionFromGooglevideoURL() throws {
        let url = try XCTUnwrap(URL(string: "https://rr1---sn.googlevideo.com/videoplayback?c=ANDROID_VR&cver=1.65.10"))
        let client = PlayerClient.forStreamURL(url)
        XCTAssertEqual(client.clientName, "ANDROID_VR")
        XCTAssertEqual(PlayerClient.rangeChunkBytes(for: url), 512 * 1024)
    }

    func testSignatureCipherParsing() {
        let raw = "s=abc123&sp=sig&url=https%3A%2F%2Fexample.com%2Fvideo"
        let parts = CipherResolver.parseSignatureCipher(raw)
        XCTAssertEqual(parts?.signature, "abc123")
        XCTAssertEqual(parts?.signatureKey, "sig")
        XCTAssertEqual(parts?.baseURL, "https://example.com/video")
    }

    func testSpotifyPlaylistIdExtraction() {
        let id = SpotifyImporter.extractPlaylistId(from: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=123")
        XCTAssertEqual(id, "37i9dQZF1DXcBWIGoYBM5M")
    }

    func testJavaScriptCoreCustomDecipher() {
        let script = "function reverseStr(s) { return s.split('').reverse().join(''); }"
        let out = CipherResolver.evaluateCustomScript(script, callFunction: "reverseStr", argument: "htinez")
        #if canImport(JavaScriptCore)
        XCTAssertEqual(out, "zenith")
        #endif
    }
}
