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
        let tab = app.tabBars.buttons["识鱼"]
        guard tab.waitForExistence(timeout: 12) else { return XCTFail("识鱼入口不可用") }
        tab.tap()
        XCTAssertTrue(app.staticTexts["自动识别等待验证"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["choose-photo"].exists)
        XCTAssertFalse(app.buttons["export-recognition-evidence"].exists)
        XCTAssertFalse(app.staticTexts["recognition-top-1"].exists)
    }
}
