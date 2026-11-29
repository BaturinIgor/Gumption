import XCTest
@testable import Gumption

@MainActor
final class AssistantTests: XCTestCase {
    func testNormalizeCleansNumberingDuplicatesAndClampsFirstStep() throws {
        let raw = [PlannedStep(text: "1. Open the laptop.", minutes: 5),
                   PlannedStep(text: "2) Open the laptop", minutes: 3),
                   PlannedStep(text: "- Find the file", minutes: 0),
                   PlannedStep(text: "", minutes: 2),
                   PlannedStep(text: "Write the first line", minutes: 90)]
        let steps = try XCTUnwrap(BreakdownRules.normalize(raw, taskTitle: "Write report"))
        XCTAssertEqual(steps.map(\.text), ["Open the laptop", "Find the file", "Write the first line"])
        XCTAssertEqual(steps[0].minutes, 2, "first step is at most 2 minutes")
        XCTAssertEqual(steps[1].minutes, 1)
        XCTAssertEqual(steps[2].minutes, BreakdownRules.maxStepMinutes)
    }

    func testNormalizeRejectsTooFewSteps() {
        XCTAssertNil(BreakdownRules.normalize([PlannedStep(text: "Do it", minutes: 5)], taskTitle: "x"))
    }

    func testNormalizeCapsAtSevenSteps() throws {
        let raw = (1...12).map { PlannedStep(text: "Step number \($0)", minutes: 3) }
        XCTAssertEqual(try XCTUnwrap(BreakdownRules.normalize(raw, taskTitle: "x")).count, 7)
    }

    func testTemplatesMatchAcrossLanguages() {
        XCTAssertEqual(TemplateBreakdown.kind(for: "Reply to landlord email"), .email)
        XCTAssertEqual(TemplateBreakdown.kind(for: "Позвонить стоматологу"), .call)
        XCTAssertEqual(TemplateBreakdown.kind(for: "Убраться в комнате"), .tidy)
        XCTAssertEqual(TemplateBreakdown.kind(for: "Steuererklärung machen"), .paperwork)
        XCTAssertEqual(TemplateBreakdown.kind(for: "Wash the dishes"), .dishes)
        XCTAssertEqual(TemplateBreakdown.kind(for: "部屋を片付ける"), .tidy)
        XCTAssertEqual(TemplateBreakdown.kind(for: "Something unusual"), .generic)
    }

    func testTemplatesFollowTheRules() {
        for kind in TemplateBreakdown.Kind.allCases {
            let title: String
            switch kind {
            case .generic: title = "zzz"
            default: title = TemplateBreakdown.keywords[kind]!.first!
            }
            for size in BreakdownSize.allCases {
                let steps = TemplateBreakdown.steps(for: title, size: size)
                XCTAssertTrue((BreakdownRules.minSteps...BreakdownRules.maxSteps).contains(steps.count), "\(kind) \(size)")
                XCTAssertLessThanOrEqual(steps[0].minutes, BreakdownRules.maxFirstStepMinutes, "\(kind)")
            }
        }
    }

    func testFreeQuotaAndPlus() async {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var plus = false
        let assistant = Assistant(quota: DailyQuota(defaults: defaults), isPlus: { plus })
        XCTAssertEqual(assistant.breakdownsLeftToday, Assistant.freeDailyBreakdowns)
        for _ in 0..<Assistant.freeDailyBreakdowns { assistant.quota.use(.breakdown) }
        XCTAssertEqual(assistant.breakdownsLeftToday, 0)
        XCTAssertFalse(assistant.nextBreakdownUsesAI)
        // Out of free AI uses: still gets steps from templates, never nothing.
        let result = await assistant.breakdown("Clean the kitchen", size: .smaller)
        XCTAssertEqual(result.source, .template)
        XCTAssertGreaterThanOrEqual(result.steps.count, 3)
        plus = true
        XCTAssertEqual(assistant.breakdownsLeftToday, .max)
    }

    func testQuotaResetsNextDay() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var quota = DailyQuota(defaults: defaults)
        quota.now = { Date(timeIntervalSince1970: 1_700_000_000) }
        quota.use(.buddy)
        XCTAssertEqual(quota.used(.buddy), 1)
        quota.now = { Date(timeIntervalSince1970: 1_700_000_000 + 86_400) }
        XCTAssertEqual(quota.used(.buddy), 0)
    }

    func testBuddySessionCountedOncePerTaskPerDay() {
        let quota = DailyQuota(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let id = UUID()
        XCTAssertFalse(quota.hasCounted(.buddy, id: id))
        quota.use(.buddy)
        quota.markCounted(.buddy, id: id)
        XCTAssertTrue(quota.hasCounted(.buddy, id: id))
        XCTAssertEqual(quota.used(.buddy), 1)
    }

    /// Plus is never offered where AI can't work: there would be nothing to sell.
    func testPlusIsNotSoldWhereAICannotRun() {
        XCTAssertFalse(AIStatus.languageUnsupported.canSellPlus)
        XCTAssertFalse(AIStatus.deviceNotEligible.canSellPlus)
        XCTAssertTrue(AIStatus.available.canSellPlus)
        XCTAssertTrue(AIStatus.notEnabled.canSellPlus)
        XCTAssertTrue(AIStatus.notReady.canSellPlus)
    }

    func testBuddyAlwaysHasALine() {
        for moment in BuddyMoment.allCases {
            XCTAssertFalse(BuddyLines.pick(moment, seed: -7).isEmpty)
        }
    }

    func testAnalyticsNeverCarriesText() {
        let params = Analytics.firebaseParameters(["steps": 4, "flag": true, "obj": [1, 2], "s": String(repeating: "a", count: 300)])
        XCTAssertEqual(params["steps"] as? Int, 4)
        XCTAssertEqual(params["flag"] as? Int, 1)
        XCTAssertNil(params["obj"])
        XCTAssertEqual((params["s"] as? String)?.count, 100)
        XCTAssertEqual(Analytics.firebaseName("taskAdded"), "task_added")
    }

    func testBuildType() {
        XCTAssertEqual(Analytics.BuildType.make(isDebug: true, isSimulator: false, isSandbox: false), .debug)
        XCTAssertEqual(Analytics.BuildType.make(isDebug: false, isSimulator: true, isSandbox: false), .debug)
        XCTAssertEqual(Analytics.BuildType.make(isDebug: false, isSimulator: false, isSandbox: true), .testflight)
        XCTAssertEqual(Analytics.BuildType.make(isDebug: false, isSimulator: false, isSandbox: false), .appstore)
    }
}
