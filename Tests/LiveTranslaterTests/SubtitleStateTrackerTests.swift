import XCTest
@testable import LiveTranslater

final class SubtitleStateTrackerTests: XCTestCase {
    func testIgnoresRepeatedIdenticalLine() async {
        let tracker = SubtitleStateTracker()
        let e1 = await tracker.ingest("hej med dig")
        let e2 = await tracker.ingest("hej med dig")
        let e3 = await tracker.ingest("hej med dig")

        XCTAssertEqual(e1, .newLine("hej med dig"))
        XCTAssertNil(e2)
        XCTAssertNil(e3)
    }

    func testIgnoresJitteryNearDuplicates() async {
        let tracker = SubtitleStateTracker()
        _ = await tracker.ingest("den store hval svømmer i havet")
        // Single stray OCR character error on the same line - should not
        // register as a new line.
        let jittery = await tracker.ingest("den store hval svemmer i havet")
        XCTAssertNil(jittery)
    }

    func testRequiresTwoConsecutiveTicksBeforeCommittingNewLine() async {
        let tracker = SubtitleStateTracker()
        _ = await tracker.ingest("første linje")

        // A single garbled frame during a transition should not commit.
        let garbled = await tracker.ingest("xzq garbled frame qxz")
        XCTAssertNil(garbled)

        // The true next line needs to be seen twice to commit.
        let firstSightOfNewLine = await tracker.ingest("anden linje")
        XCTAssertNil(firstSightOfNewLine)

        let confirmed = await tracker.ingest("anden linje")
        XCTAssertEqual(confirmed, .newLine("anden linje"))
    }

    func testRequiresTwoConsecutiveBlanksBeforeClearing() async {
        let tracker = SubtitleStateTracker()
        _ = await tracker.ingest("en sætning der bliver læst op")

        let firstBlank = await tracker.ingest("")
        XCTAssertNil(firstBlank)

        let secondBlank = await tracker.ingest("")
        XCTAssertEqual(secondBlank, .cleared)
    }

    func testSingleDroppedFrameDoesNotResetState() async {
        let tracker = SubtitleStateTracker()
        _ = await tracker.ingest("stabil linje")

        // One dropped/blank OCR tick mid-line shouldn't clear state.
        let droppedFrame = await tracker.ingest("")
        XCTAssertNil(droppedFrame)

        // Line reappears identically - should still be recognized as "same".
        let stillSame = await tracker.ingest("stabil linje")
        XCTAssertNil(stillSame)
    }

    func testNewLineAfterClearedIsSpokenPromptly() async {
        let tracker = SubtitleStateTracker()
        _ = await tracker.ingest("linje et")
        _ = await tracker.ingest("")
        _ = await tracker.ingest("")

        let firstSight = await tracker.ingest("linje to")
        XCTAssertNil(firstSight)
        let confirmed = await tracker.ingest("linje to")
        XCTAssertEqual(confirmed, .newLine("linje to"))
    }

    func testLevenshteinDistanceBasic() {
        XCTAssertEqual(SubtitleStateTracker.levenshteinDistance("kat", "kat"), 0)
        XCTAssertEqual(SubtitleStateTracker.levenshteinDistance("kat", "hat"), 1)
        XCTAssertEqual(SubtitleStateTracker.levenshteinDistance("", "abc"), 3)
    }
}
