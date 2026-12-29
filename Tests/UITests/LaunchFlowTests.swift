import CryptoKit
import UIKit
import XCTest

final class LaunchFlowTests: XCTestCase {
    @MainActor
    func testHomeOpensCaptureAndFishGuideTabs() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.descendants(matching:.any)["home-brand-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["open-recognition"].exists)

        openGuide(app)
        XCTAssertTrue(app.navigationBars["鱼种目录"].waitForExistence(timeout: 3))

        app.tabBars.buttons["识鱼"].tap()
        XCTAssertTrue(app.navigationBars["拍照识鱼"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["choose-photo"].exists)
    }

    @MainActor
    func testManualCatchIsSavedAndReadableAfterRelaunch() {
        let app = XCUIApplication()
        app.launch()

        app.buttons["open-catch-archive"].tap()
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
        app.buttons["open-catch-archive"].tap()

        XCTAssertTrue(app.staticTexts["鳙鱼"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLicensedPhotoRunsRecognitionAndPersistsConfirmedCatch() throws {
        guard let photoURL = Bundle(for: LaunchFlowTests.self)
            .url(forResource: "yellow_catfish_cc_by_3_0", withExtension: "jpg")
        else {
            XCTFail("The licensed smoke photo is missing from the UI test bundle.")
            return
        }
        let photoData = try Data(contentsOf: photoURL)
        let photoSHA256 = SHA256.hash(data: photoData).map { String(format: "%02x", $0) }.joined()
        let storyToken = "R11-SMOKE-\(UUID().uuidString.prefix(8))"

        let app = XCUIApplication()
        app.launchArguments = [
            "--recognition-candidate-admission",
            "--recognition-test-fixture",
            "--recognition-test-export-evidence"
        ]
        #if compiler(>=6.2)
        let runVisionPOC = true
        if runVisionPOC {
            app.launchArguments.append("--vision-seedbox-poc")
        }
        #else
        let runVisionPOC = false
        #endif
        app.launchEnvironment["YUJIAN_TEST_IMAGE_BASE64"] = photoData.base64EncodedString()
        app.launch()
        openGuide(app)

        let recognitionTab = app.tabBars.buttons["识鱼"]
        XCTAssertTrue(recognitionTab.waitForExistence(timeout: 10))
        recognitionTab.tap()

        let predictionLabel = app.staticTexts
            .containing(NSPredicate(format: "label BEGINSWITH %@", "模型预测："))
            .firstMatch
        XCTAssertTrue(predictionLabel.waitForExistence(timeout: 180), "The App did not finish real model inference or open the Result form.")
        XCTAssertTrue(app.staticTexts["classifier-tensor-contract"].exists)
        XCTAssertTrue(app.staticTexts["recognition-result-photo-sha"].label.contains(String(photoSHA256.prefix(12))))
        XCTAssertTrue(app.staticTexts["recognition-top-1"].exists)
        addScreenshot("actual-model-result", from: app)
        if runVisionPOC {
            let visionSummary = app.staticTexts
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Vision SeedBox POC："))
                .firstMatch
            XCTAssertTrue(visionSummary.waitForExistence(timeout: 300), "The Xcode 27 Vision POC did not record an outcome for the detector attempt.")
            if #available(iOS 27.0, *) {
                XCTAssertTrue(visionSummary.label.contains("fast="))
                XCTAssertTrue(visionSummary.label.contains("balanced="))
                XCTAssertTrue(visionSummary.label.contains("accurate="))
            } else {
                XCTAssertTrue(visionSummary.label.contains("UNAVAILABLE_ON_CURRENT_SIMULATOR_OS"))
            }
            addScreenshot("vision-seedbox-poc-modes", from: app)
        }

        let saveButton = app.buttons["save-catch"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 30), "The recognized Result form did not open automatically.")
        XCTAssertTrue(predictionLabel.exists)
        let predictedSpeciesName = predictionLabel.label.replacingOccurrences(of: "模型预测：", with: "")
        let correctionCandidates = [
            "鳙鱼", "青鱼", "鳊鱼 / 武昌鱼", "鲶鱼", "鲤鱼", "鲫鱼", "草鱼", "加州鲈",
            "鳜鱼", "白条", "白鲢", "黑鱼", "罗非鱼", "翘嘴鲌", "黄骨鱼"
        ].filter { $0 != predictedSpeciesName }

        let speciesPicker = app.descendants(matching: .any)
            .matching(identifier: "catch-species-picker")
            .firstMatch
        XCTAssertTrue(speciesPicker.waitForExistence(timeout: 10))
        speciesPicker.tap()
        let alternateOption = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label IN %@", "catch-species-option-", correctionCandidates)
        ).firstMatch
        XCTAssertTrue(alternateOption.waitForExistence(timeout: 10), "No alternate species option was exposed by the picker.")
        let alternateSpeciesName = alternateOption.label
        alternateOption.tap()
        XCTAssertTrue(app.staticTexts["recognition-correction-status"].waitForExistence(timeout: 5))
        addScreenshot("editable-recognition-result-form", from: app)

        let lengthField = app.textFields["catch-length"]
        XCTAssertTrue(lengthField.waitForExistence(timeout: 5))
        tapAndWaitForKeyboardFocus(lengthField)
        lengthField.typeText("34.5")
        let nextFieldButton = app.buttons["catch-focus-next"]
        XCTAssertTrue(nextFieldButton.waitForExistence(timeout: 5))
        nextFieldButton.tap()
        let weightField = app.textFields["catch-weight"]
        XCTAssertTrue(weightField.waitForExistence(timeout: 5))
        waitForKeyboardFocus(weightField)
        weightField.typeText("2.1")
        nextFieldButton.tap()
        let locationField = app.textFields["catch-location"]
        XCTAssertTrue(locationField.waitForExistence(timeout: 5))
        waitForKeyboardFocus(locationField)
        locationField.typeText("巢湖")
        nextFieldButton.tap()
        let storyField = app.descendants(matching: .any)
            .matching(identifier: "catch-story")
            .firstMatch
        XCTAssertTrue(storyField.waitForExistence(timeout: 5))
        waitForKeyboardFocus(storyField)
        storyField.typeText(storyToken)
        let doneFieldButton = app.buttons["catch-focus-done"]
        XCTAssertTrue(doneFieldButton.waitForExistence(timeout: 5))
        doneFieldButton.tap()

        XCTAssertTrue(saveButton.isHittable)
        saveButton.tap()
        let saveAlert = app.alerts["鱼获已保存"]
        XCTAssertTrue(saveAlert.waitForExistence(timeout: 20))
        XCTAssertTrue(saveAlert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "回读")).firstMatch.exists)
        saveAlert.buttons["完成"].tap()

        let recognitionResultButton = app.buttons["recognition-result"]
        XCTAssertTrue(recognitionResultButton.waitForExistence(timeout: 10))
        recognitionResultButton.tap()
        let duplicateSaveButton = app.buttons["save-catch"]
        XCTAssertTrue(duplicateSaveButton.waitForExistence(timeout: 10))
        duplicateSaveButton.tap()
        let duplicateAlert = app.alerts["鱼获已保存"]
        XCTAssertTrue(duplicateAlert.waitForExistence(timeout: 10))
        XCTAssertTrue(duplicateAlert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "不会重复创建")).firstMatch.exists)
        duplicateAlert.buttons["完成"].tap()

        app.tabBars.buttons["鱼获"].tap()
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 3) {
            searchField.tap()
            searchField.typeText(storyToken)
        }
        let confirmedCatch = app.staticTexts[alternateSpeciesName].firstMatch
        XCTAssertTrue(confirmedCatch.waitForExistence(timeout: 10), "The saved candidate was not present in the catch archive.")
        confirmedCatch.tap()

        let catchProvenance = app.staticTexts["catch-entry-source"]
        XCTAssertTrue(catchProvenance.waitForExistence(timeout: 5))
        XCTAssertTrue(catchProvenance.label.contains("候选验证中"))
        XCTAssertTrue(app.staticTexts[storyToken].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", predictedSpeciesName)).firstMatch.exists)
        addScreenshot("saved-recognition-catch-detail", from: app)

        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["识鱼"].tap()
        let exportButton = app.buttons["export-recognition-evidence"]
        XCTAssertTrue(exportButton.waitForExistence(timeout: 10), "Evidence export is unavailable for the completed attempt.")
        exportButton.tap()
        XCTAssertTrue(app.staticTexts["evidence-export-status"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["evidence-export-status"].label.contains("Evidence ZIP 已写入测试验证目录"))

        app.terminate()
        app.launchArguments = []
        app.launchEnvironment = [:]
        app.launch()
        app.buttons["open-catch-archive"].tap()
        let relaunchedSearchField = app.searchFields.firstMatch
        if relaunchedSearchField.waitForExistence(timeout: 3) {
            relaunchedSearchField.tap()
            relaunchedSearchField.typeText(storyToken)
        }
        XCTAssertTrue(app.staticTexts[alternateSpeciesName].waitForExistence(timeout: 10))
        app.staticTexts[alternateSpeciesName].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[storyToken].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", predictedSpeciesName)).firstMatch.exists)
    }

    @MainActor
    func testGeneratedBlankImageIsRejectedBeforeClassifier() throws {
        let photoData = try solidJPEG(width: 640, height: 480, color: .black)
        let app = XCUIApplication()
        app.launchArguments = ["--recognition-candidate-admission", "--recognition-test-fixture"]
        app.launchEnvironment["YUJIAN_TEST_IMAGE_BASE64"] = photoData.base64EncodedString()
        app.launch()
        openGuide(app)
        app.tabBars.buttons["识鱼"].tap()
        XCTAssertTrue(app.staticTexts["检测状态：未检测到鱼"].waitForExistence(timeout: 180))
        XCTAssertFalse(app.staticTexts["classifier-tensor-contract"].exists)
        XCTAssertFalse(app.staticTexts["recognition-top-1"].exists)
        XCTAssertFalse(app.buttons["open-recognition-result-form"].exists)
    }

    @MainActor
    func testCorruptImageFailsWithoutRecognitionResult() {
        let app = XCUIApplication()
        app.launchArguments = ["--recognition-candidate-admission", "--recognition-test-fixture"]
        app.launchEnvironment["YUJIAN_TEST_IMAGE_BASE64"] = Data("not an image".utf8).base64EncodedString()
        app.launch()
        openGuide(app)
        app.tabBars.buttons["识鱼"].tap()
        XCTAssertTrue(app.alerts["模型联调失败"].waitForExistence(timeout: 180))
        XCTAssertFalse(app.staticTexts["recognition-result-photo-sha"].exists)
        XCTAssertFalse(app.staticTexts["classifier-tensor-contract"].exists)
    }

    @MainActor
    private func openGuide(_ app: XCUIApplication) {
        let guide=app.buttons.matching(NSPredicate(format:"label == %@ OR label CONTAINS %@", "鱼鉴","累计鱼种")).firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout:8))
        guide.tap()
    }

    @MainActor
    func testArchiveReturnsToHomeWithoutMask() {
        let app=XCUIApplication()
        app.launch()
        let open=app.buttons["open-catch-archive"]
        XCTAssertTrue(open.waitForExistence(timeout:8))
        open.tap()
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(app.buttons["open-recognition"].waitForExistence(timeout:5))
    }

    @MainActor
    func testHomeAlbumCancellationDoesNotOpenCamera() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-isolated-archive"]
        app.launch()
        let album = app.buttons["从相册选择"]
        XCTAssertTrue(album.waitForExistence(timeout: 8))
        album.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消","Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        cancel.tap()
        XCTAssertTrue(app.buttons["open-catch-archive"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts["相机不可用"].exists)
    }

    @MainActor
    func testHomeSwitchesLocalRecordsWithoutContour() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-isolated-archive"]
        app.launch()
        let archive = app.buttons["open-catch-archive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 8))
        archive.tap()
        let add = app.buttons["add-manual-catch"]
        for _ in 0..<2 {
            XCTAssertTrue(add.waitForExistence(timeout: 8))
            add.tap()
            let save = app.buttons["save-catch"]
            XCTAssertTrue(save.waitForExistence(timeout: 8))
            save.tap()
            let alert = app.alerts["鱼获已保存"]
            XCTAssertTrue(alert.waitForExistence(timeout: 10))
            alert.buttons["完成"].tap()
            XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        }
        app.tabBars.buttons["首页"].tap()
        let next = app.buttons["下一条鱼获"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        next.tap()
        let previous = app.buttons["上一条鱼获"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["open-recognition"].exists)
        // Exercise real SwiftUI hit testing, including the old shadow overlap.
        for y: CGFloat in [0.05, 0.5, 0.95] {
            for x: CGFloat in [0.05, 0.5, 0.95] {
                XCTAssertTrue(archive.waitForExistence(timeout: 5))
                XCTAssertGreaterThanOrEqual(archive.frame.width, 44)
                XCTAssertGreaterThanOrEqual(archive.frame.height, 44)
                archive.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
                guard add.waitForExistence(timeout: 5) else {
                    XCTFail("Archive missed at \(x), \(y)")
                    return
                }
                app.tabBars.buttons["首页"].tap()
                XCTAssertTrue(next.waitForExistence(timeout: 5))
            }
        }
    }

    @MainActor
    private func addScreenshot(_ name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func tapAndWaitForKeyboardFocus(_ field: XCUIElement) {
        field.tap()
        let firstWait = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"),
            object: field
        )
        guard XCTWaiter.wait(for: [firstWait], timeout: 3) != .completed else { return }

        field.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        waitForKeyboardFocus(field)
    }

    @MainActor
    private func waitForKeyboardFocus(_ field: XCUIElement) {
        let focusWait = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"),
            object: field
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [focusWait], timeout: 5),
            .completed,
            "Text input did not receive keyboard focus: \(field.identifier)"
        )
    }

    private func solidJPEG(width: Int, height: Int, color: UIColor) throws -> Data {
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        guard let data = image.jpegData(compressionQuality: 0.95) else {
            throw NSError(domain: "LaunchFlowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not encode the generated test image."])
        }
        return data
    }
}
