import XCTest

@MainActor
final class ScheduleBrowsingTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ seed: String, plan prefix: String, then button: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", seed]
        app.launch()
        let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        let open = app.buttons[button]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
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

    func testComparingAndStarringSchedules() {
        let app = launch("-seed-sample", plan: "Fall 2026", then: "2 schedules fit")
        XCTAssertTrue(app.staticTexts["2 schedules fit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Schedule 1 of 2"].exists)
        XCTAssertTrue(element(app, startingWith: "Days on campus, 2").exists)
        XCTAssertTrue(element(app, startingWith: "Gaps between classes, 1 hr 30 min").exists)
        XCTAssertTrue(element(app, startingWith: "First class, 9").exists)
        XCTAssertTrue(element(app, startingWith: "Last class, 12:15").exists)
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 02").exists)
        XCTAssertTrue(element(app, startingWith: "MATH 120 · Section 01").exists)
        XCTAssertFalse(element(app, startingWith: "CHEM 101 · Section 03").exists)
        XCTAssertTrue(app.buttons["Previous schedule"].exists && !app.buttons["Previous schedule"].isEnabled)
        capture(app, "20-schedules-fewest-days")

        app.buttons["Shortest gaps"].tap()
        XCTAssertTrue(app.staticTexts["Schedule 2 of 2"].waitForExistence(timeout: 2), "the schedule on screen stays put when the order changes")
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 02").exists)
        app.buttons["Previous schedule"].tap()
        XCTAssertTrue(app.staticTexts["Schedule 1 of 2"].waitForExistence(timeout: 2))
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 03").exists)
        XCTAssertTrue(element(app, startingWith: "Days on campus, 4").exists)
        XCTAssertTrue(element(app, startingWith: "Gaps between classes, None").exists)
        capture(app, "21-schedules-shortest-gaps")

        app.buttons["Star schedule"].tap()
        XCTAssertTrue(app.buttons["Unstar schedule"].waitForExistence(timeout: 2))
        app.buttons["Fewest days"].tap()
        XCTAssertTrue(app.staticTexts["Schedule 1 of 2, starred"].waitForExistence(timeout: 2), "starred schedules come first")
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 03").exists)

        goBack(app)
        app.buttons["2 schedules fit"].tap()
        XCTAssertTrue(app.staticTexts["Schedule 1 of 2, starred"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 03").exists)
        app.buttons["Unstar schedule"].tap()
        XCTAssertTrue(app.staticTexts["Schedule 2 of 2"].waitForExistence(timeout: 2), "unstarring keeps the schedule on screen")
        app.buttons["Previous schedule"].tap()
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 02").waitForExistence(timeout: 2))

        element(app, startingWith: "CHEM 101 · Section 02").tap()
        XCTAssertTrue(app.textFields["Course code"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["Course code"].value as? String, "CHEM 101")
    }

    func testEditingTheInputsRefreshesTheResultsAndDropsInvalidStars() {
        let app = launch("-seed-sample", plan: "Fall 2026", then: "2 schedules fit")
        XCTAssertTrue(app.staticTexts["2 schedules fit"].waitForExistence(timeout: 5))
        app.buttons["Star schedule"].tap()
        XCTAssertTrue(app.buttons["Unstar schedule"].waitForExistence(timeout: 2))
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 02").exists)

        element(app, startingWith: "CHEM 101 · Section 02").tap()
        let options = app.buttons["Section 02 options"]
        XCTAssertTrue(options.waitForExistence(timeout: 3))
        options.tap()
        app.buttons["Delete section"].tap()
        goBack(app)

        XCTAssertTrue(app.staticTexts["1 schedule fits"].waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, startingWith: "CHEM 101 · Section 02").exists)
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 03").exists)
        XCTAssertTrue(app.buttons["Star schedule"].exists, "the deleted section's star is gone")
        XCTAssertFalse(app.buttons["Previous schedule"].exists)
        capture(app, "22-one-schedule")
    }

    func testNothingFitsBecauseOfWorkNamesTheLabAndLinksToTheInputs() {
        let app = launch("-seed-conflicts", plan: "Conflict work", then: "No schedule fits")
        XCTAssertTrue(app.staticTexts["No schedule fits"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["CHEM 101 overlaps Work"].exists)
        XCTAssertTrue(element(app, startingWith: "CHEM 101 · Section 01 · Lab, Tue 3–4 PM").exists)
        XCTAssertTrue(app.staticTexts["Conflicting times, not a schedule"].exists)
        XCTAssertFalse(app.buttons["Star schedule"].exists)
        XCTAssertFalse(app.staticTexts["Schedule 1 of 1"].exists)
        XCTAssertTrue(app.buttons["CHEM 101, Section 01 · Lab, Tuesday 3–4 PM, conflict"].exists)
        capture(app, "23-nothing-fits-work")

        app.buttons["Edit Work"].tap()
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["Name"].value as? String, "Work")
        goBack(app)
        app.buttons["Edit CHEM 101"].tap()
        XCTAssertEqual(app.textFields["Course code"].value as? String, "CHEM 101")
    }

    func testNothingFitsBecauseTwoCoursesAlwaysOverlap() {
        let app = launch("-seed-conflicts", plan: "Conflict courses", then: "No schedule fits")
        XCTAssertTrue(app.staticTexts["ENGL 100 and MATH 120 don’t fit together"].exists || app.staticTexts["ENGL 100 and MATH 120 don't fit together"].exists)
        XCTAssertTrue(element(app, startingWith: "ENGL 100 · Section 01 · Lecture, Mon 9–10 AM, overlaps MATH 120").exists)
        XCTAssertTrue(element(app, startingWith: "ENGL 100 · Section 02 · Lecture, Mon 10–11 AM, overlaps MATH 120").exists)
        XCTAssertTrue(app.buttons["Edit ENGL 100"].exists && app.buttons["Edit MATH 120"].exists)
        XCTAssertFalse(app.buttons["Star schedule"].exists)
        capture(app, "24-nothing-fits-courses")

        app.buttons["Agenda"].tap()
        XCTAssertTrue(app.buttons["MATH 120, Section 01 · Lecture, Monday 9:30–10:30 AM, conflict"].waitForExistence(timeout: 2))
        app.buttons["Edit MATH 120"].tap()
        XCTAssertEqual(app.textFields["Course code"].value as? String, "MATH 120")
    }
}
