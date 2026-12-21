import XCTest
@testable import ZenithLyrics

final class ZenithLyricsTests: XCTestCase {

    func testEnhancedLrcWordSyncAndEntityDecoding() throws {
        let raw = """
        [00:10.00]<00:10.00>I&#x27;m <00:10.50>flying <00:11.20>high
        [00:14.00]<00:14.00>To <00:14.40>Zenith
        """
        let parsed = try XCTUnwrap(EnhancedLrcParser.parse(raw, providerName: "SimpMusic"))
        XCTAssertEqual(parsed.syncKind, .word)
        XCTAssertEqual(parsed.lines.count, 2)
        XCTAssertEqual(parsed.lines[0].words.first?.text, "I'm")
        XCTAssertEqual(parsed.lines[0].words[1].progress(at: 10_850), 0.5, accuracy: 0.05)
    }

    func testTtmlWordTimingParser() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body><div>
            <p begin="00:05.000" end="00:08.000" ttm:agent="v1">
              <span begin="00:05.000" end="00:05.600">Hello</span>
              <span begin="00:05.600" end="00:06.800">World</span>
            </p>
          </div></body>
        </tt>
        """
        let parsed = TtmlLyricsParser.parse(xml, providerName: "BetterLyrics")
        XCTAssertEqual(parsed?.syncKind, .word)
        XCTAssertEqual(parsed?.lines.first?.words.count, 2)
        XCTAssertEqual(parsed?.lines.first?.words.last?.text, "World")
    }
}
