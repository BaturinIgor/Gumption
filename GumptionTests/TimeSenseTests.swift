import XCTest
@testable import Gumption

final class TimeSenseTests: XCTestCase {
    private func comparison(_ estimate: Int, _ actual: Int) -> EstimateComparison {
        EstimateComparison.make(estimateMinutes: estimate, focusSeconds: TimeInterval(actual * 60))!
    }

    func testNoComparisonWithoutEstimateOrFocus() {
        XCTAssertNil(EstimateComparison.make(estimateMinutes: nil, focusSeconds: 600))
        XCTAssertNil(EstimateComparison.make(estimateMinutes: 0, focusSeconds: 600))
        XCTAssertNil(EstimateComparison.make(estimateMinutes: 10, focusSeconds: 30))
    }

    func testVerdicts() {
        XCTAssertEqual(comparison(10, 6).verdict, .quicker)
        XCTAssertEqual(comparison(10, 11).verdict, .close)
        XCTAssertEqual(comparison(10, 17).verdict, .longer)
    }

    func testTypicalNeedsHistory() {
        XCTAssertNil(TimeSense.typicalMultiplier([comparison(10, 20), comparison(10, 20)]))
    }

    func testTypicalIsMedianRoundedToHalf() {
        let history = [comparison(10, 20), comparison(10, 25), comparison(10, 100)]
        XCTAssertEqual(TimeSense.typicalMultiplier(history), 2.5)
    }

    func testGoodGuessesSaySomethingNeutral() {
        let history = [comparison(10, 10), comparison(10, 11), comparison(10, 9)]
        XCTAssertNil(TimeSense.typicalMultiplier(history))
    }

    func testMultiplierIsCapped() {
        let history = [comparison(1, 30), comparison(1, 30), comparison(1, 30)]
        XCTAssertEqual(TimeSense.typicalMultiplier(history), 4)
    }
}

final class StuckReasonTests: XCTestCase {
    func testEveryReasonSuggestsSomething() {
        XCTAssertEqual(StuckReason.allCases.count, 4)
        XCTAssertEqual(StuckReason.tired.suggestion, .breakTime)
        XCTAssertEqual(StuckReason.scary.suggestion, .smallerStep)
        XCTAssertEqual(StuckReason.unclear.suggestion, .split)
    }

    func testCopyHasNoGuilt() {
        let banned = ["overdue", "late", "missed", "behind", "lazy", "should", "streak"]
        for reason in StuckReason.allCases {
            let text = (reason.title + " " + reason.buddyTip).lowercased()
            for word in banned { XCTAssertFalse(text.contains(word), text) }
        }
    }
}

final class FocusReturnTests: XCTestCase {
    func testNudgesOnlyWhileSessionStillRuns() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(FocusReturn.fireDate(minimizedAt: start, sessionEndsAt: start.addingTimeInterval(600)),
                       start.addingTimeInterval(180))
        XCTAssertNil(FocusReturn.fireDate(minimizedAt: start, sessionEndsAt: start.addingTimeInterval(120)))
    }
}
