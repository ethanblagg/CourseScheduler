import XCTest

@MainActor
final class WorkflowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + arguments
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }

    private func element(_ app: XCUIApplication, startingWith prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func goBack(_ app: XCUIApplication) {
        app.buttons["BackButton"].firstMatch.tap()
    }

    private func openPlan(_ app: XCUIApplication, _ prefix: String, then button: String) {
        let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        let open = app.buttons[button]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
    }

    private func addCourse(_ app: XCUIApplication, code: String, days: [String]) {
        app.buttons["Add course"].tap()
        let field = app.textFields["Course code"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        let focused = expectation(for: NSPredicate { _, _ in (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false }, evaluatedWith: field)
        wait(for: [focused], timeout: 3)
        field.typeText(code)
        for day in days { app.buttons[day].tap() }
        app.buttons["Start"].tap()
        app.buttons["End"].tap()
        goBack(app)
    }

    func testWholeJourneyFromAnEmptyPlanToAStarredSchedule() {
        let app = launch()
        XCTAssertTrue(app.textFields["Plan name"].waitForExistence(timeout: 5))
        addCourse(app, code: "BIO 110", days: ["Monday", "Wednesday"])
        XCTAssertTrue(app.buttons["1 schedule fits"].waitForExistence(timeout: 3))
        addCourse(app, code: "CHEM 101", days: ["Monday"])

        let none = app.buttons["No schedule fits"]
        XCTAssertTrue(none.waitForExistence(timeout: 3))
        none.tap()
        XCTAssertTrue(app.staticTexts["No schedule fits"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["BIO 110 and CHEM 101 don't fit together"].exists)
        XCTAssertFalse(app.buttons["Star schedule"].exists)
        capture(app, "30-journey-no-fit")

        app.buttons["Edit CHEM 101"].tap()
        XCTAssertTrue(app.buttons["Monday"].waitForExistence(timeout: 3))
        app.buttons["Monday"].tap()
        app.buttons["Tuesday"].tap()
        goBack(app)

        XCTAssertTrue(app.staticTexts["1 schedule fits"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No schedule fits"].exists)
        XCTAssertTrue(element(app, startingWith: "BIO 110 · Section 01").exists)
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 01").exists)
        app.buttons["Star schedule"].tap()
        XCTAssertTrue(app.buttons["Unstar schedule"].waitForExistence(timeout: 2))
        capture(app, "31-journey-starred")

        goBack(app)
        XCTAssertTrue(app.buttons["1 schedule fits"].waitForExistence(timeout: 3))
        goBack(app)
        let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Spring' OR label BEGINSWITH 'Fall'")).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 3))
        plan.tap()
        app.buttons["1 schedule fits"].tap()
        XCTAssertTrue(app.buttons["Unstar schedule"].waitForExistence(timeout: 3), "the star is still there after reopening")
    }

    // Calendar blocks keep their true duration (a 15-minute class is thin) and the hour and day labels are hidden
    // from VoiceOver on purpose: every block and column already announces its day and time.
    private func ignoringThinCalendarBlocks(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        if issue.auditType == .elementDetection { return issue.element == nil }
        return issue.auditType == .hitRegion && issue.element?.label.contains(" · ") == true
    }

    func testSchedulesAndNoFitPassAnAccessibilityAudit() throws {
        let app = launch(["-seed-sample", "-seed-conflicts"])
        let types: XCUIAccessibilityAuditType = [.hitRegion, .sufficientElementDescription, .elementDetection, .trait]
        openPlan(app, "Fall 2026", then: "2 schedules fit")
        XCTAssertTrue(app.staticTexts["2 schedules fit"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: types, ignoringThinCalendarBlocks)
        for control in ["Previous schedule", "Next schedule", "Calendar options"] {
            XCTAssertGreaterThanOrEqual(app.buttons[control].frame.height, 44, control)
            XCTAssertGreaterThanOrEqual(app.buttons[control].frame.width, 44, control)
        }
        goBack(app)
        goBack(app)

        openPlan(app, "Conflict courses", then: "No schedule fits")
        XCTAssertTrue(app.staticTexts["No schedule fits"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: types, ignoringThinCalendarBlocks)
        XCTAssertGreaterThanOrEqual(app.buttons["Edit ENGL 100"].frame.height, 44)
    }

    func testLargerTextKeepsTheComparisonUsable() {
        let app = launch(["-seed-sample", "-seed-conflicts", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        openPlan(app, "Fall 2026", then: "2 schedules fit")
        XCTAssertTrue(app.staticTexts["2 schedules fit"].waitForExistence(timeout: 3))
        for control in ["Fewest days", "Shortest gaps", "Next schedule"] {
            XCTAssertTrue(app.buttons[control].isHittable, control)
            XCTAssertLessThanOrEqual(app.buttons[control].frame.maxX, app.frame.maxX, control)
        }
        XCTAssertTrue(element(app, startingWith: "Days on campus, 2").exists)
        capture(app, "32-schedules-largest-text")
        goBack(app)
        goBack(app)

        openPlan(app, "Conflict courses", then: "No schedule fits")
        XCTAssertTrue(app.buttons["Edit MATH 120"].waitForExistence(timeout: 3))
        for control in ["Edit ENGL 100", "Edit MATH 120"] {
            XCTAssertLessThanOrEqual(app.buttons[control].frame.maxX, app.frame.maxX, control)
        }
        capture(app, "33-no-fit-largest-text")
    }

    func testDarkAppearance() {
        XCUIDevice.shared.appearance = .dark
        let app = launch(["-seed-sample", "-seed-conflicts"])
        openPlan(app, "Fall 2026", then: "2 schedules fit")
        XCTAssertTrue(app.staticTexts["2 schedules fit"].waitForExistence(timeout: 3))
        capture(app, "34-schedules-dark")
        goBack(app)
        goBack(app)
        openPlan(app, "Conflict work", then: "No schedule fits")
        XCTAssertTrue(app.staticTexts["No schedule fits"].waitForExistence(timeout: 3))
        capture(app, "35-no-fit-dark")
    }
}
