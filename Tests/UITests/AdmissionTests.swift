import XCTest

final class AdmissionTests: XCTestCase {
    @MainActor
    func testRecognitionClosedByDefault() {
        verifyClosed([])
    }

    #if !DEBUG
    @MainActor
    func testReleaseRejectsCandidateArguments() {
        verifyClosed(["--recognition-candidate-admission", "--recognition-test-fixture",
                      "--recognition-test-export-evidence", "--vision-seedbox-poc"])
    }
    #endif

    @MainActor
    private func verifyClosed(_ arguments: [String]) {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        defer { app.terminate() }
        // Home hides the tab bar. Enter the guide from either home state first.
        let guide = app.buttons.matching(
            NSPredicate(format: "label == %@ OR label CONTAINS %@", "鱼鉴", "累计鱼种")
        ).firstMatch
        guard guide.waitForExistence(timeout: 8) else { return XCTFail("首页鱼鉴入口不可用") }
        guide.tap()
        let tab = app.tabBars.buttons["识鱼"]
        guard tab.waitForExistence(timeout: 12) else { return XCTFail("识鱼入口不可用") }
        tab.tap()
        XCTAssertTrue(app.staticTexts["自动识别等待验证"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["choose-photo"].exists)
        XCTAssertFalse(app.buttons["export-recognition-evidence"].exists)
        XCTAssertFalse(app.staticTexts["recognition-top-1"].exists)
    }
}
