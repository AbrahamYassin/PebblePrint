import XCTest
@testable import PebbleProtocol

final class PebbleProtocolTests: XCTestCase {
    func testControlFrameUsesEscapeAndCarriageReturn() {
        XCTAssertEqual(PebbleProtocol.control("Rtp"), Data([0x1B, 0x52, 0x74, 0x70, 0x0D]))
    }

    func testMonochromeJobIsAcceptedByOfflineSimulator() throws {
        let frame = try PebbleMonochromeFrame(bytes: Data(repeating: 0, count: PebbleMonochromeFrame.byteCount))
        let summary = try PebbleOfflineSimulator.inspectMonochromeJob(PebbleJob.monochrome(frame: frame).data)
        XCTAssertEqual(summary.bitmapBytes, 82_296)
        XCTAssertEqual(summary.trailingPaddingBytes, 64)
    }

    func testRejectsIncorrectFrameSize() {
        XCTAssertThrowsError(try PebbleMonochromeFrame(bytes: Data(repeating: 0, count: 1)))
    }
}
