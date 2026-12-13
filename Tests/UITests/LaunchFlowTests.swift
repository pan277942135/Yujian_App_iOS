import UIKit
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
        XCTAssertTrue(app.staticTexts["自动识别等待验证"].exists)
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

    @MainActor
    func testPhotosPickerRecognitionPersistsAndExportsSameEvidenceAfterRelaunch() {
        let storyToken = "PHOTO-LIBRARY-\(UUID().uuidString.prefix(8))"
        let app = XCUIApplication()
        app.launchArguments = [
            "--recognition-candidate-admission",
            "--recognition-test-export-evidence"
        ]
        app.launch()

        let recognitionTab = app.tabBars.buttons["识鱼"]
        XCTAssertTrue(recognitionTab.waitForExistence(timeout: 10))
        recognitionTab.tap()
        let choosePhotoButton = app.buttons["choose-photo"]
        XCTAssertTrue(choosePhotoButton.waitForExistence(timeout: 5))
        choosePhotoButton.tap()

        let systemPhotosPicker = app.navigationBars["Photos"]
        XCTAssertTrue(systemPhotosPicker.waitForExistence(timeout: 20), "The App did not present the system Photos picker.")
        let pickerMediaItem = visiblePhotosPickerMedia(in: app, below: systemPhotosPicker)
        XCTAssertNotNil(pickerMediaItem, "No visible photo tile could be identified from the current Photos accessibility tree. See the attached tree.")
        guard let pickerMediaItem else { return }
        addScreenshot("system-photos-picker-library", from: app)
        let mediaRole = pickerMediaItem.elementType
        let mediaLabel = pickerMediaItem.label
        let mediaFrame = pickerMediaItem.frame
        let mediaIsEnabled = pickerMediaItem.isEnabled
        let mediaIsHittable = pickerMediaItem.isHittable
        let mediaActivation = mediaIsHittable
            ? "ACCESSIBILITY_ELEMENT_TAP"
            : "RELATIVE_CENTER_TAP_ON_VISIBLE_ACCESSIBILITY_MEDIA_ELEMENT"
        XCTAssertTrue(mediaIsEnabled, "The visible Photos media element was disabled.")
        addTextAttachment(
            "photos-picker-media-activation",
            contents: "method=\(mediaActivation) role=\(mediaRole) label=\(mediaLabel) enabled=\(mediaIsEnabled) hittable=\(mediaIsHittable) frame=\(NSCoder.string(for: mediaFrame))"
        )
        if mediaIsHittable {
            pickerMediaItem.tap()
        } else {
            pickerMediaItem.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let addPhotoButton = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH[cd] %@ OR label BEGINSWITH[cd] %@ OR label BEGINSWITH[cd] %@ OR label BEGINSWITH[cd] %@",
            "Add", "添加", "Done", "完成"
        )).firstMatch
        if waitForVisibleEnabledElement(addPhotoButton, timeout: 5) {
            addPhotoButton.tap()
        } else {
            XCTAssertTrue(choosePhotoButton.waitForExistence(timeout: 10), "Selecting the photo did not return from the system picker.")
        }

        let predictionLabel = app.staticTexts["recognition-predicted-species"]
        XCTAssertTrue(predictionLabel.waitForExistence(timeout: 240), "The App did not finish real model inference or present the independent Result page.")
        let predictedSpeciesName = predictionLabel.label.replacingOccurrences(of: "模型识别：", with: "")
        let attemptLabel = app.staticTexts["recognition-attempt-id"]
        XCTAssertTrue(attemptLabel.waitForExistence(timeout: 5))
        let attemptID = attemptLabel.label
            .replacingOccurrences(of: "识别编号 · ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(attemptID.isEmpty)
        let photoSHAElement = app.staticTexts["recognition-result-photo-sha"]
        XCTAssertTrue(photoSHAElement.waitForExistence(timeout: 5))
        let recognizedPhotoSHA = photoSHAElement.label
            .components(separatedBy: "·").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        XCTAssertEqual(recognizedPhotoSHA.count, 64)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "recognition-result-photo-preview").firstMatch.exists)
        XCTAssertTrue(app.staticTexts["classifier-tensor-contract"].exists)
        XCTAssertTrue(app.staticTexts["recognition-top-1"].exists)
        addScreenshot("photos-picker-actual-model-result-page", from: app)

        let subjectLiftPOCButton = app.buttons["run-visionkit-subject-lift-poc"]
        for _ in 0..<5 where !subjectLiftPOCButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(subjectLiftPOCButton.waitForExistence(timeout: 5))
        XCTAssertTrue(subjectLiftPOCButton.isHittable)
        subjectLiftPOCButton.tap()
        XCTAssertTrue(app.navigationBars["VisionKit 主体提取 POC"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["visionkit-subject-attempt-id"].label, attemptID)
        XCTAssertTrue(app.staticTexts["visionkit-subject-photo-sha"].label.contains(recognizedPhotoSHA))
        XCTAssertTrue(app.buttons["visionkit-start-subject-analysis"].exists)
        addScreenshot("visionkit-subject-poc-entry-same-photos-picker-attempt", from: app)
        app.buttons["关闭"].tap()

        #if compiler(>=6.2)
        let visionButton = app.buttons["run-vision-mask-diagnostics"]
        let shouldRunVisionPOC = ProcessInfo.processInfo.environment["YUJIAN_RUN_VISION_POC"] == "1"
        if shouldRunVisionPOC, visionButton.waitForExistence(timeout: 5) {
            visionButton.tap()
            let visionSummary = app.staticTexts["vision-mask-poc-summary"]
            XCTAssertTrue(visionSummary.waitForExistence(timeout: 300), "Vision did not record a same-attempt Mask result.")
            let maskStatus = app.staticTexts["mask-acceptance-status"]
            XCTAssertTrue(maskStatus.waitForExistence(timeout: 5))
            if maskStatus.label.contains("Vision Mask 候选轮廓") {
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "recognition-result-photo-preview").firstMatch.exists)
                addScreenshot("real-vision-mask-visible-on-result", from: app)
            } else {
                XCTAssertEqual(maskStatus.label, "识鱼记录流程通过，轮廓待验")
            }
            addScreenshot("vision-mask-acceptance-status", from: app)
        }
        #endif

        let saveButton = app.buttons["save-catch"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 30), "The independent Result page did not expose its save action.")
        let correctionCandidates = [
            "鳙鱼", "青鱼", "鳊鱼 / 武昌鱼", "鲶鱼", "鲤鱼", "鲫鱼", "草鱼", "加州鲈",
            "鳜鱼", "白条", "白鲢", "黑鱼", "罗非鱼", "翘嘴鲌", "黄骨鱼"
        ].filter { $0 != predictedSpeciesName }
        let speciesPicker = app.descendants(matching: .any)
            .matching(identifier: "catch-species-picker")
            .firstMatch
        for _ in 0..<4 {
            if speciesPicker.exists && speciesPicker.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(speciesPicker.waitForExistence(timeout: 10))
        XCTAssertTrue(speciesPicker.isHittable)
        speciesPicker.tap()
        let speciesOptions = app.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND label IN %@",
                "catch-species-option-",
                correctionCandidates
            )
        )
        XCTAssertTrue(speciesOptions.firstMatch.waitForExistence(timeout: 10), "Expanding fish selection exposed no alternate species button.")
        var alternateOption: XCUIElement?
        for _ in 0..<12 {
            alternateOption = speciesOptions.allElementsBoundByIndex.first {
                correctionCandidates.contains($0.label) && $0.isEnabled && $0.isHittable
            }
            if alternateOption != nil { break }
            app.swipeUp()
        }
        guard let alternateOption else {
            XCTFail("Fish selection exposed no visible, enabled alternate species button after scrolling.")
            return
        }
        addScreenshot("fish-species-selection-list-open", from: app)
        let alternateSpeciesName = alternateOption.label
        alternateOption.tap()
        let correctionStatus = app.staticTexts["recognition-correction-status"]
        XCTAssertTrue(correctionStatus.waitForExistence(timeout: 5))
        XCTAssertEqual(correctionStatus.label, "你已改为：\(alternateSpeciesName)。模型预测会单独保留。")
        addScreenshot("editable-recognition-result-page", from: app)

        let storyField = app.descendants(matching: .any)
            .matching(identifier: "catch-story")
            .firstMatch
        for _ in 0..<4 {
            if storyField.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(storyField.waitForExistence(timeout: 5), "The Result form's story editor did not appear after scrolling.")
        tapAndWaitForKeyboardFocus(storyField)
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

        app.tabBars.buttons["鱼获"].tap()
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 3) {
            searchField.tap()
            searchField.typeText(storyToken)
        }
        let confirmedCatch = app.staticTexts[alternateSpeciesName].firstMatch
        XCTAssertTrue(confirmedCatch.waitForExistence(timeout: 10), "The saved candidate was not present in the catch archive.")
        confirmedCatch.tap()
        XCTAssertTrue(app.staticTexts["catch-entry-source"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["catch-entry-source"].label.contains("候选验证中"))
        XCTAssertTrue(app.staticTexts[storyToken].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", predictedSpeciesName)).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["catch-detail-recognition-attempt-id"].label.contains(attemptID))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "catch-detail-photo").firstMatch.exists)
        addScreenshot("saved-recognition-catch-detail-before-relaunch", from: app)

        app.terminate()
        app.launchArguments = []
        app.launchEnvironment = [:]
        app.launch()
        app.tabBars.buttons["鱼获"].tap()
        let relaunchedSearchField = app.searchFields.firstMatch
        if relaunchedSearchField.waitForExistence(timeout: 3) {
            relaunchedSearchField.tap()
            relaunchedSearchField.typeText(storyToken)
        }
        XCTAssertTrue(app.staticTexts[alternateSpeciesName].waitForExistence(timeout: 10))
        app.staticTexts[alternateSpeciesName].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[storyToken].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", predictedSpeciesName)).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["catch-detail-recognition-attempt-id"].label.contains(attemptID))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "catch-detail-photo").firstMatch.exists)
        addScreenshot("recognition-catch-readback-after-relaunch", from: app)

        let exportButton = app.buttons["export-and-open-recognition-evidence"]
        XCTAssertTrue(exportButton.waitForExistence(timeout: 10), "The relaunched saved catch did not expose its same-attempt Evidence ZIP.")
        for _ in 0..<4 where !exportButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(exportButton.isHittable)
        exportButton.tap()
        addScreenshot("before-system-files-export-presentation", from: app)
        completeSystemFileExport(app)

        XCTAssertTrue(app.navigationBars["Evidence ZIP 已打开"].waitForExistence(timeout: 20))
        let reopenedAttemptID = app.staticTexts["evidence-zip-attempt-id"]
        XCTAssertTrue(reopenedAttemptID.waitForExistence(timeout: 20), "The exported ZIP preview did not show its manifest Attempt ID.")
        XCTAssertEqual(reopenedAttemptID.label, attemptID)
        let reopenedPhotoSHA = app.staticTexts["evidence-zip-photo-sha"]
        XCTAssertTrue(reopenedPhotoSHA.waitForExistence(timeout: 20), "The exported ZIP preview did not show its manifest photo SHA.")
        let exportedPhotoSHA = reopenedPhotoSHA.label
        XCTAssertEqual(exportedPhotoSHA, recognizedPhotoSHA)
        XCTAssertTrue(app.staticTexts["manifest.json"].exists)
        let resultSummaryEntry = app.staticTexts["result_summary.json"]
        for _ in 0..<8 where !resultSummaryEntry.exists {
            app.swipeUp()
        }
        XCTAssertTrue(
            resultSummaryEntry.waitForExistence(timeout: 5),
            "The reopened ZIP preview did not expose its validated result_summary.json entry after scrolling."
        )
        addScreenshot("exported-and-opened-same-recognition-evidence-zip", from: app)
    }

    @MainActor
    func testGeneratedBlankImageIsRejectedBeforeClassifier() throws {
        let photoData = try solidJPEG(width: 640, height: 480, color: .black)
        let app = XCUIApplication()
        app.launchArguments = ["--recognition-candidate-admission", "--recognition-test-fixture"]
        app.launchEnvironment["YUJIAN_TEST_IMAGE_BASE64"] = photoData.base64EncodedString()
        app.launch()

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

        app.tabBars.buttons["识鱼"].tap()
        XCTAssertTrue(app.alerts["模型联调失败"].waitForExistence(timeout: 180))
        XCTAssertFalse(app.staticTexts["recognition-result-photo-sha"].exists)
        XCTAssertFalse(app.staticTexts["classifier-tensor-contract"].exists)
    }

    @MainActor
    private func addScreenshot(_ name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func completeSystemFileExport(_ app: XCUIApplication) {
        let locationNames = ["On My iPhone", "在我的 iPhone 上"]
        let location = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@", locationNames))
            .firstMatch
        if waitForVisibleEnabledElement(location, timeout: 5) {
            location.tap()
        }

        let saveNames = Set(["Save", "保存", "Move", "移动"])
        let filesDeadline = ProcessInfo.processInfo.systemUptime + 20
        var filesTree = app.debugDescription
        var buttonInventory = ""
        var saveButton: XCUIElement?
        var useAccessibilityCoordinate = false
        repeat {
            filesTree = app.debugDescription
            let currentButtonLabels = accessibilityButtonLabels(in: filesTree)
            var currentInventory = currentButtonLabels.map {
                "role=button label=\($0.debugDescription) exposedByCurrentFilesAccessibilityTree=true"
            }
            for label in currentButtonLabels where saveNames.contains(label) {
                let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
                guard button.exists else {
                    currentInventory.append("role=button label=\(label.debugDescription) exists=false")
                    continue
                }

                let frame = button.frame
                let isVisible = frame.width > 0 && frame.height > 0 && app.frame.intersects(frame)
                let isEnabled = button.isEnabled
                let isHittable = button.isHittable
                currentInventory.append(
                    "role=\(button.elementType) label=\(button.label.debugDescription) enabled=\(isEnabled) visibleInAppFrame=\(isVisible) hittable=\(isHittable) frame=\(NSCoder.string(for: frame))"
                )
                if isVisible && isEnabled {
                    saveButton = button
                    useAccessibilityCoordinate = !isHittable
                    break
                }
            }
            buttonInventory = currentInventory.isEmpty
                ? "Current accessibility tree exposed no Save/保存/Move/移动 button-role candidate."
                : currentInventory.joined(separator: "\n")
            if saveButton != nil { break }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while ProcessInfo.processInfo.systemUptime < filesDeadline

        addTextAttachment("files-export-accessibility-tree", contents: filesTree)
        addTextAttachment("files-export-visible-buttons", contents: buttonInventory)

        guard let saveButton else {
            XCTFail("Files did not expose a visible, enabled Save/保存/Move/移动 button. Current button candidates:\n\(buttonInventory)\nAccessibility tree:\n\(filesTree)")
            return
        }
        addScreenshot("system-files-visible-confirmation-page", from: app)
        XCTAssertTrue(saveNames.contains(saveButton.label.trimmingCharacters(in: .whitespacesAndNewlines)))
        XCTAssertTrue(app.frame.intersects(saveButton.frame))
        XCTAssertTrue(saveButton.isEnabled)
        if useAccessibilityCoordinate {
            saveButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            saveButton.tap()
        }
    }

    @MainActor
    private func waitForVisibleEnabledElement(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        repeat {
            if element.exists && element.isHittable && element.isEnabled { return true }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while ProcessInfo.processInfo.systemUptime < deadline
        return false
    }

    @MainActor
    private func visiblePhotosPickerMedia(in app: XCUIApplication, below navigationBar: XCUIElement) -> XCUIElement? {
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        var latestTree = app.debugDescription
        var latestCandidate = "No single-photo accessibility leaf was found."
        repeat {
            latestTree = app.debugDescription
            if let mediaLabel = firstPhotoMediaLeafLabel(in: latestTree) {
                let mediaItem = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label == %@", mediaLabel))
                    .firstMatch
                if mediaItem.exists {
                    let mediaFrame = mediaItem.frame
                    let applicationFrame = app.frame
                    let aspectRatio = mediaFrame.height > 0 ? mediaFrame.width / mediaFrame.height : 0
                    let isVisiblePhotoTile = applicationFrame.intersects(mediaFrame)
                        && mediaFrame.minY >= navigationBar.frame.maxY
                        && mediaFrame.width >= applicationFrame.width * 0.20
                        && mediaFrame.height >= applicationFrame.height * 0.08
                        && (0.65...1.45).contains(aspectRatio)
                    let isHittable = mediaItem.isHittable
                    latestCandidate = "role=\(mediaItem.elementType) label=\(mediaLabel.debugDescription) enabled=\(mediaItem.isEnabled) hittable=\(isHittable) frame=\(NSCoder.string(for: mediaFrame))"
                    if isVisiblePhotoTile {
                        addTextAttachment("photos-picker-accessibility-tree", contents: latestTree)
                        addTextAttachment("photos-picker-visible-media-elements", contents: latestCandidate)
                        return mediaItem
                    }
                } else {
                    latestCandidate = "Photo leaf disappeared before its label query resolved: \(mediaLabel.debugDescription)"
                }
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while ProcessInfo.processInfo.systemUptime < deadline

        addTextAttachment("photos-picker-accessibility-tree", contents: latestTree)
        addTextAttachment("photos-picker-visible-media-elements", contents: latestCandidate)
        return nil
    }

    @MainActor
    private func firstPhotoMediaLeafLabel(in accessibilityTree: String) -> String? {
        for line in accessibilityTree.split(separator: "\n") {
            guard let labelStart = line.range(of: "label: '")?.upperBound,
                  let labelEnd = line[labelStart...].firstIndex(of: "'")
            else { continue }
            let label = String(line[labelStart..<labelEnd])
            guard label.hasPrefix("Photo,"),
                  label.components(separatedBy: "Photo,").count == 2
            else { continue }
            return label
        }
        return nil
    }

    @MainActor
    private func accessibilityButtonLabels(in accessibilityTree: String) -> [String] {
        var labels: [String] = []
        for line in accessibilityTree.split(separator: "\n") {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            guard trimmedLine.hasPrefix("Button,"),
                  let labelStart = trimmedLine.range(of: "label: '")?.upperBound,
                  let labelEnd = trimmedLine[labelStart...].firstIndex(of: "'")
            else { continue }
            labels.append(String(trimmedLine[labelStart..<labelEnd]))
        }
        return labels
    }

    @MainActor
    private func addTextAttachment(_ name: String, contents: String) {
        let attachment = XCTAttachment(string: contents)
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
