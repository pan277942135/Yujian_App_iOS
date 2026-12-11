import XCTest

final class LaunchFlowTests: XCTestCase {
    @MainActor
    func testHomeOpensCaptureAndFishGuideTabs() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["home-brand-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["open-recognition"].exists)

        app.tabBars.buttons["鱼鉴"].tap()
        XCTAssertTrue(app.navigationBars["鱼种目录"].waitForExistence(timeout: 3))

        app.tabBars.buttons["识鱼"].tap()
        XCTAssertTrue(app.navigationBars["拍照识鱼"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["choose-photo"].exists)
    }

    @MainActor
    func testManualCatchIsSavedAndReadableAfterRelaunch() {
        let app = XCUIApplication()
        app.launch()

        app.tabBars.buttons["鱼获"].tap()
        let addButton = app.buttons["add-manual-catch"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        let saveButton = app.buttons["save-catch"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()

        let saveAlert = app.alerts["鱼获已保存"]
        XCTAssertTrue(saveAlert.waitForExistence(timeout: 5))
        XCTAssertTrue(saveAlert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "回读")).firstMatch.exists)
        saveAlert.buttons["完成"].tap()

        XCTAssertTrue(app.staticTexts["鳙鱼"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        app.tabBars.buttons["鱼获"].tap()

        XCTAssertTrue(app.staticTexts["鳙鱼"].waitForExistence(timeout: 5))
    }
}
