import XCTest
@testable import Gumption

final class PickerTests: XCTestCase {
    private func c(_ energy: Int, minutes: Int? = nil) -> TaskPicker.Candidate {
        TaskPicker.Candidate(id: UUID(), energy: energy, nextStepMinutes: minutes, createdAt: .now)
    }

    func testLowEnergyNeverGetsHeavyTaskWhenALightOneExists() {
        let light = c(0), heavy = c(2)
        for _ in 0..<50 {
            XCTAssertEqual(TaskPicker.pick(from: [light, heavy], energy: .low, excluding: []), light.id)
        }
    }

    func testRerollDoesNotRepeatUntilAllShown() {
        let tasks = [c(1), c(1), c(1)]
        var shown = Set<UUID>()
        for _ in tasks {
            let id = try! XCTUnwrap(TaskPicker.pick(from: tasks, energy: .some, excluding: shown))
            XCTAssertFalse(shown.contains(id))
            shown.insert(id)
        }
        XCTAssertNotNil(TaskPicker.pick(from: tasks, energy: .some, excluding: shown), "after all were shown, picks again")
    }

    func testNothingFitsStillOffersTheGentlestTask() {
        let medium = c(1), heavy = c(2)
        XCTAssertEqual(TaskPicker.pick(from: [heavy, medium], energy: .low, excluding: []), medium.id)
    }

    func testLowEnergyPrefersTinyNextStep() {
        let tiny = c(0, minutes: 2), long = c(0, minutes: 20)
        for _ in 0..<30 {
            XCTAssertEqual(TaskPicker.pick(from: [tiny, long], energy: .low, excluding: []), tiny.id)
        }
    }

    func testEmpty() {
        XCTAssertNil(TaskPicker.pick(from: [], energy: .lots, excluding: []))
    }

    func testWelcomeBack() {
        let now = Date()
        XCTAssertFalse(WelcomeBack.isReturning(lastActive: nil, now: now), "first launch is not a return")
        XCTAssertFalse(WelcomeBack.isReturning(lastActive: now.addingTimeInterval(-6 * 86_400), now: now))
        XCTAssertTrue(WelcomeBack.isReturning(lastActive: now.addingTimeInterval(-7 * 86_400), now: now))
        XCTAssertTrue(WelcomeBack.isStale(updatedAt: now.addingTimeInterval(-15 * 86_400), now: now))
        XCTAssertFalse(WelcomeBack.isStale(updatedAt: now.addingTimeInterval(-3 * 86_400), now: now))
    }
}
