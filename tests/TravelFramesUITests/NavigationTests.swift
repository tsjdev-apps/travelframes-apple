import XCTest
import UIKit

@MainActor
final class NavigationTests: XCTestCase {
    func testStyleValuesCustomHexAndRestoration() {
        let app = exportApp(outcome: "saved")
        selectTool("style", in: app)
        XCTAssertTrue(app.segmentedControls["editorTools"].exists)
        for name in ["Photo Spacing", "Outer Margin"] {
            let slider = app.sliders[name]
            reveal(slider, in: app)
            slider.adjust(toNormalizedSliderPosition: 0.5)
        }
        XCTAssertEqual(app.sliders["Photo Spacing"].value as? String, app.sliders["Outer Margin"].value as? String)
        XCTAssertTrue(app.staticTexts["styleValue.Photo Spacing"].label.contains("%"))
        let hex = app.textFields["canvasHex"]
        reveal(hex, in: app)
        hex.tap()
        let old = hex.value as? String ?? ""
        hex.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "#2F6BFF\n")
        XCTAssertEqual(hex.value as? String, "#2F6BFF")
        XCTAssertFalse(app.staticTexts["canvasHexError"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "canvasColorPicker").firstMatch.exists)
        attachScreenshot(name: "Style-native-tools-custom-color")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launch()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft.")).firstMatch.tap()
        selectTool("style", in: app)
        reveal(hex, in: app)
        XCTAssertEqual(hex.value as? String, "#2F6BFF")
        XCTAssertEqual(app.sliders["Photo Spacing"].value as? String, app.sliders["Outer Margin"].value as? String)
    }

    func testRefinementReviewStates() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-import", "-AppleLanguages", "(en)"]
        app.launch()
        app.buttons["newCollage"].tap()
        XCTAssertTrue(app.otherElements["canvas"].waitForExistence(timeout: 5))
        attachScreenshot(name: "Refinement-blank")
        selectTool("photos", in: app)
        for count in 1...6 {
            tapPhotoImport(in: app)
            app.buttons["testPicker.choose"].tap()
            expectation(for: NSPredicate(format: "label == %@", count == 1 ? "1 photo added" : "\(count) photos added"), evaluatedWith: app.staticTexts["importResult"])
            waitForExpectations(timeout: 10)
            if count == 3 || count == 6 {
                attachScreenshot(name: "Refinement-\(count)-photos")
            }
        }
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset.")).firstMatch.tap()
        attachScreenshot(name: "Refinement-selected-frame")
        app.buttons["saveToPhotos"].tap()
        XCTAssertTrue(app.buttons["exportConfirm"].waitForExistence(timeout: 5))
        attachScreenshot(name: "Refinement-export")
        app.buttons["Cancel"].tap()
        app.buttons["aboutTravelFrames"].tap()
        XCTAssertTrue(app.buttons["aboutDone"].waitForExistence(timeout: 5))
        attachScreenshot(name: "About-normal")
        app.buttons["aboutDone"].tap()
        XCTAssertFalse(app.buttons["fromFiles"].exists)
        let selected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND selected == true", "asset.")).firstMatch
        let oldID = selected.identifier
        reveal(app.buttons["replacePhoto"], in: app)
        app.buttons["replacePhoto"].tap()
        app.buttons["testPicker.cancel"].tap()
        XCTAssertTrue(app.buttons[oldID].exists)
        app.buttons["replacePhoto"].tap()
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons[oldID])
        waitForExpectations(timeout: 10)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset.")).count, 6)

    }

    func testRecentTileBoundsRemainStableDuringThumbnailArrival() {
        let app = exportApp(outcome: "saved")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        for _ in 0..<2 {
            app.buttons["newCollage"].tap()
            selectTool("photos", in: app)
            tapPhotoImport(in: app)
            app.buttons["testPicker.choose"].tap()
            expectation(for: NSPredicate(format: "label == %@", "1 photo added"), evaluatedWith: app.staticTexts["importResult"])
            waitForExpectations(timeout: 10)
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        let delayedTile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft.")).firstMatch.identifier
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launchArguments.append("--ui-testing-delay-thumbnail=\(delayedTile.dropFirst("recentDraft.".count))")
        app.launch()
        let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft.")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        let bounds = recent.frame
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft."))
        let tileBounds = Dictionary(uniqueKeysWithValues: tiles.allElementsBoundByIndex.map { ($0.identifier, $0.frame) })
        let actionBounds = app.buttons["newCollage"].frame
        let identifier = recent.identifier
        attachScreenshot(name: "Overview-before-thumbnail")
        let release = app.buttons["testReleaseThumbnail"]
        XCTAssertEqual(release.value as? String, "waiting")
        release.tap()
        expectation(for: NSPredicate(format: "value == %@", "loaded"), evaluatedWith: release)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(recent.frame, bounds)
        for (identifier, frame) in tileBounds { XCTAssertEqual(app.buttons[identifier].frame, frame) }
        XCTAssertEqual(app.buttons["newCollage"].frame, actionBounds)
        XCTAssertEqual(recent.identifier, identifier)
        attachScreenshot(name: "Overview-after-thumbnail")
        recent.tap()
        XCTAssertEqual(app.otherElements["canvas"].value as? String, String(identifier.dropFirst("recentDraft.".count)))
    }

    func testAppearancePreservesEditedDocumentAcrossAbout() {
        let app = exportApp(outcome: "saved")
        let identity = app.otherElements["canvas"].value as? String
        let frame = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset.")).firstMatch
        let selected = frame.identifier
        frame.tap()
        reveal(app.sliders["cropZoom"], in: app)
        app.sliders["cropZoom"].adjust(toNormalizedSliderPosition: 0.4)
        let zoom = app.sliders["cropZoom"].value as? String
        selectTool("style", in: app)
        let background = app.buttons["canvasBackground"]
        reveal(background, in: app)
        background.tap()
        app.buttons["Ocean"].tap()
        app.buttons["aboutTravelFrames"].tap()
        let version = app.staticTexts["aboutVersion"]
        XCTAssertTrue(version.waitForExistence(timeout: 5))
        if ProcessInfo.processInfo.environment["TRAVELFRAMES_THEME_DRIVER"] == "1" {
            let old = version.value as? String ?? "light"
            print("TRAVELFRAMES_THEME_READY")
            expectation(for: NSPredicate(format: "value != %@", old), evaluatedWith: version)
            waitForExpectations(timeout: 30)
            attachScreenshot(name: "About-live-theme-change")
        }
        app.buttons["aboutDone"].tap()
        XCTAssertEqual(app.otherElements["canvas"].value as? String, identity)
        assertSelectedTool("style", in: app)
        XCTAssertTrue(background.label.contains("Ocean"))
        XCTAssertTrue(app.buttons[selected].isSelected)
        selectTool("photos", in: app)
        reveal(app.sliders["cropZoom"], in: app)
        XCTAssertEqual(app.sliders["cropZoom"].value as? String, zoom)
        app.buttons["saveToPhotos"].tap()
        XCTAssertTrue(app.buttons["exportConfirm"].waitForExistence(timeout: 5))
        attachScreenshot(name: "Export-after-appearance-review")
        app.buttons["Cancel"].tap()
        XCTAssertEqual(app.otherElements["canvas"].value as? String, identity)
    }

    func testAboutMailFallbackAndDismissal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-mail-unavailable", "--ui-testing-large-text", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        app.buttons["aboutTravelFrames"].tap()
        XCTAssertTrue(app.buttons["aboutDone"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["aboutVersion"].label.hasPrefix("Version "))
        XCTAssertFalse(app.staticTexts["aboutVersion"].label.contains("Unbekannt"))
        let email = app.buttons["aboutEmail"]
        for _ in 0..<8 where !email.isHittable { app.scrollViews["aboutScroll"].swipeUp() }
        XCTAssertTrue(email.isHittable)
        attachScreenshot(name: "About-German-large")
        email.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts["apps@tsjdev-apps.de"].exists)
        app.buttons["E-Mail-Adresse kopieren"].tap()
        XCTAssertTrue(app.buttons["aboutDone"].isHittable)
        app.buttons["aboutDone"].tap()
        XCTAssertTrue(app.buttons["newCollage"].isHittable)
    }

    func testSaveFormatCancellationProgressAndSuccess() {
        let app = exportApp(outcome: "progress")
        let identity = app.otherElements["canvas"].value as? String
        app.buttons["saveToPhotos"].tap()
        XCTAssertTrue(app.buttons["exportConfirm"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertEqual(app.otherElements["canvas"].value as? String, identity)
        app.buttons["saveToPhotos"].tap()
        app.segmentedControls["exportFormat"].buttons["PNG"].tap()
        app.buttons["exportConfirm"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "exportProgress").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["exportSaved"].waitForExistence(timeout: 10))
        attachScreenshot(name: "Export-confirmed")
        app.buttons["Close"].tap()
        XCTAssertEqual(app.otherElements["canvas"].value as? String, identity)
        app.buttons["saveToPhotos"].tap()
        XCTAssertTrue(app.buttons["exportConfirm"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
    }

    func testGermanLargeTextExportDenialAndRetry() { verifyExportFailure(outcome: "denied") }
    func testGermanLargeTextExportWriteFailureAndRetry() { verifyExportFailure(outcome: "failed") }

    private func verifyExportFailure(outcome: String) {
        let app = exportApp(outcome: outcome, german: true)
        app.buttons["saveToPhotos"].tap()
        app.buttons["exportConfirm"].tap()
        let failure = app.staticTexts["exportFailure"]
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertTrue(failure.label.contains("Entwurf"))
        XCTAssertEqual(app.buttons["exportRetry"].label, "Erneut versuchen")
        XCTAssertFalse(app.staticTexts["exportSaved"].exists)
        attachScreenshot(name: "German-export-\(outcome)")
        app.buttons["exportRetry"].tap()
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        app.buttons["Schließen"].tap()
        XCTAssertTrue(toolChooser(in: app).waitForExistence(timeout: 5))
        reveal(toolChooser(in: app), in: app, down: true)
        selectTool("style", in: app)
        XCTAssertTrue(app.sliders["Photo Spacing"].waitForExistence(timeout: 5))
    }

    private func exportApp(outcome: String, german: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-import", "--ui-testing-export=\(outcome)",
            "-AppleLanguages", german ? "(de)" : "(en)", "-AppleLocale", german ? "de_DE" : "en_US"]
        if german { app.launchArguments.append("--ui-testing-large-text") }
        app.launch()
        app.buttons["newCollage"].tap()
        XCTAssertFalse(app.buttons["saveToPhotos"].isEnabled)
        selectTool("photos", in: app)
        tapPhotoImport(in: app)
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "label == %@", german ? "1 Foto hinzugefügt" : "1 photo added"), evaluatedWith: app.staticTexts["importResult"])
        waitForExpectations(timeout: 10)
        return app
    }

    func testEnglishNavigation() { verifyNavigation(language: "en", title: "New Collage") }
    func testGermanNavigation() { verifyNavigation(language: "de", title: "Neue Collage") }
    func testGermanDarkAccessibilityNavigation() {
        verifyNavigation(language: "de", title: "Neue Collage", largeText: true)
    }

    func testImportCancelPartialRetryReopenAndDelete() { verifyImport(language: "en") }
    func testGermanLargeTextImportRecovery() { verifyImport(language: "de", largeText: true) }

    func testGermanLayoutSelectionRatioAndRestoration() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-import", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        app.buttons["newCollage"].tap()
        app.buttons["layoutImport"].tap()
        app.buttons["testPicker.choose"].tap()
        let result = app.staticTexts["importResult"]
        expectation(for: NSPredicate(format: "label == %@", "1 Foto hinzugefügt"), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        tapPhotoImport(in: app)
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "label == %@", "2 Fotos hinzugefügt"), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        selectTool("layout", in: app)
        let choice = app.buttons["layout.two.rows.v1"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        expectation(for: NSPredicate(format: "selected == true"), evaluatedWith: choice)
        waitForExpectations(timeout: 5)
        app.buttons["canvasRatio"].tap()
        app.buttons["Story 9:16"].tap()
        XCTAssertTrue(choice.isSelected)
        let photoFrames = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset."))
        XCTAssertEqual(photoFrames.count, 2)
        let positions = Dictionary(uniqueKeysWithValues: photoFrames.allElementsBoundByIndex.map { ($0.identifier, $0.frame) })
        choice.tap()
        for frame in photoFrames.allElementsBoundByIndex { XCTAssertEqual(frame.frame, positions[frame.identifier]) }
        let screenshot = XCUIScreen.main.screenshot().image.cgImage!
        let pixelScale = CGFloat(screenshot.width) / app.frame.width
        for frame in photoFrames.allElementsBoundByIndex {
            XCTAssertTrue(frame.isHittable)
            // Both controlled photos are orange at their center. This catches a
            // clipped/blank cell even if its accessibility element still exists.
            let sampleRect = CGRect(x: frame.frame.midX * pixelScale, y: frame.frame.midY * pixelScale, width: 1, height: 1)
            let sample = screenshot.cropping(to: sampleRect)!
            var pixel: [UInt8] = [0, 0, 0, 0]
            pixel.withUnsafeMutableBytes { bytes in
                let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            XCTAssertGreaterThan(Int(pixel[0]) - Int(pixel[2]), 100, "Every frame must display its imported photo")
        }
        attachScreenshot(name: "German-story-layout")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(choice.isSelected)
        XCUIDevice.shared.orientation = .portrait
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launch()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft.")).firstMatch.tap()
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        XCTAssertTrue(choice.isSelected)
        XCTAssertTrue(app.buttons["canvasRatio"].label.contains("9:16"))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset.")).count, 2)
    }

    func testCropTapSwapStyleAndReopening() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-import", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["newCollage"].tap()
        selectTool("photos", in: app)
        for count in 1...3 {
            tapPhotoImport(in: app)
            app.buttons["testPicker.choose"].tap()
            expectation(for: NSPredicate(format: "label == %@", count == 1 ? "1 photo added" : "\(count) photos added"), evaluatedWith: app.staticTexts["importResult"])
            waitForExpectations(timeout: 10)
        }
        selectTool("layout", in: app)
        app.buttons["layout.three.top.v1"].tap()
        let frames = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset."))
        XCTAssertEqual(frames.count, 3)
        let main = frames.allElementsBoundByIndex.min { $0.frame.minY < $1.frame.minY }!
        let mainID = main.identifier
        main.tap()
        let zoom = app.sliders["cropZoom"]
        reveal(zoom, in: app)
        zoom.adjust(toNormalizedSliderPosition: 0.4)
        let zoomValue = zoom.value as? String
        reveal(app.buttons["Move photo up"], in: app)
        app.buttons["Move photo up"].tap()
        let position = app.staticTexts["cropPosition"].label
        let details = frames.allElementsBoundByIndex.filter { $0.identifier != mainID }.sorted { $0.frame.minX < $1.frame.minX }.map { app.buttons[$0.identifier] }
        details[0].tap()
        reveal(app.buttons["swapPhotos"], in: app)
        app.buttons["swapPhotos"].tap()
        reveal(app.buttons["cancelSwap"], in: app)
        app.buttons["cancelSwap"].tap()
        app.buttons["swapPhotos"].tap()
        details[1].tap()
        XCTAssertGreaterThan(details[0].frame.minX, details[1].frame.minX)
        let swappedPositions = Dictionary(uniqueKeysWithValues: frames.allElementsBoundByIndex.map { ($0.identifier, $0.frame) })
        reveal(toolChooser(in: app), in: app, down: true)
        selectTool("style", in: app)
        var styles: [String: String] = [:]
        for name in ["Photo Spacing", "Outer Margin", "Corner Radius"] {
            let slider = app.sliders[name]
            reveal(slider, in: app)
            slider.adjust(toNormalizedSliderPosition: 0.4)
            styles[name] = slider.value as? String
        }
        let background = app.buttons["canvasBackground"]
        reveal(background, in: app)
        background.tap()
        app.buttons["Ocean"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launchArguments.append("--ui-testing-dark")
        app.launch()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft.")).firstMatch.tap()
        app.buttons[mainID].tap()
        reveal(app.sliders["cropZoom"], in: app)
        XCTAssertEqual(app.sliders["cropZoom"].value as? String, zoomValue)
        reveal(app.staticTexts["cropPosition"], in: app)
        XCTAssertEqual(app.staticTexts["cropPosition"].label, position)
        // Assignments are identified by stable asset IDs, independent of labels.
        let restored = frames.allElementsBoundByIndex.filter { $0.identifier != mainID }.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(restored.first?.identifier, details[1].identifier)
        XCTAssertEqual(swappedPositions.count, 3)
        reveal(toolChooser(in: app), in: app, down: true)
        selectTool("style", in: app)
        for name in ["Photo Spacing", "Outer Margin", "Corner Radius"] {
            reveal(app.sliders[name], in: app)
            XCTAssertEqual(app.sliders[name].value as? String, styles[name])
        }
        reveal(background, in: app)
        XCTAssertTrue(background.label.contains("Ocean"))
        attachScreenshot(name: "Phase4-restored-dark")
    }

    private func toolChooser(in app: XCUIApplication) -> XCUIElement {
        let segmented = app.segmentedControls["editorTools"]
        return segmented.exists ? segmented : app.buttons["editorTools"]
    }

    private func toolTitle(_ key: String, in app: XCUIApplication) -> String {
        let german = app.launchArguments.contains("(de)")
        switch key {
        case "photos": return german ? "Fotos" : "Photos"
        case "style": return german ? "Stil" : "Style"
        default: return "Layout"
        }
    }

    private func selectTool(_ key: String, in app: XCUIApplication) {
        let chooser = toolChooser(in: app)
        reveal(chooser, in: app, down: true)
        let label = toolTitle(key, in: app)
        if app.segmentedControls["editorTools"].exists {
            chooser.buttons[label].tap()
        } else {
            chooser.tap()
            app.buttons[label].tap()
        }
    }

    private func assertSelectedTool(_ key: String, in app: XCUIApplication) {
        let label = toolTitle(key, in: app)
        if app.segmentedControls["editorTools"].exists {
            XCTAssertTrue(app.segmentedControls["editorTools"].buttons[label].isSelected)
        } else {
            XCTAssertEqual(toolChooser(in: app).value as? String, label)
        }
    }

    private func tapPhotoImport(in app: XCUIApplication) {
        let button = app.buttons["fromPhotos"]
        reveal(button, in: app)
        button.tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, down: Bool = false) {
        let panel = app.scrollViews["toolPanel"]
        let dragX = max(0.5, 1 - 24 / panel.frame.width)
        for attempt in 0..<24 {
            let exists = element.exists
            let frame = exists ? element.frame : .zero
            let isTool = exists && element.identifier == "editorTools"
            let fullyVisible = frame.minY >= panel.frame.minY + 8 && frame.maxY <= panel.frame.maxY - 32
            let pinnedTool = isTool && frame.maxY <= panel.frame.minY + 8
            if element.isHittable && (pinnedTool || fullyVisible) { break }
            let above = exists ? frame.minY < panel.frame.minY + 8 : (attempt < 12 ? down : !down)
            // The inset padding is clear of slider tracks and native window handles.
            let start = panel.coordinate(withNormalizedOffset: CGVector(dx: dragX, dy: above ? 0.4 : 0.6))
            let end = panel.coordinate(withNormalizedOffset: CGVector(dx: dragX, dy: above ? 0.6 : 0.4))
            start.press(forDuration: 0, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        if !element.isHittable { attachScreenshot(name: "Unreachable-\(element.identifier)") }
        XCTAssertTrue(element.isHittable)
    }

    private func verifyImport(language: String, largeText: Bool = false) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-import", "--ui-testing-partial-import", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_DE" : "en_US"]
        if largeText { app.launchArguments += ["--ui-testing-large-text", "--ui-testing-dark"] }
        let counts = language == "de" ? ["0 Fotos hinzugefügt", "1 Foto hinzugefügt", "2 Fotos hinzugefügt", "3 Fotos hinzugefügt"] : ["0 photos added", "1 photo added", "2 photos added", "3 photos added"]
        app.launch()
        app.buttons["newCollage"].tap()
        selectTool("photos", in: app)
        tapPhotoImport(in: app)
        app.buttons["testPicker.cancel"].tap()
        XCTAssertEqual(app.staticTexts["importResult"].label, counts[0])
        tapPhotoImport(in: app)
        app.buttons["testPicker.choose"].tap()
        let result = app.staticTexts["importResult"]
        expectation(for: NSPredicate(format: "label == %@", counts[1]), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        tapPhotoImport(in: app)
        app.buttons["testPicker.cancel"].tap()
        XCTAssertEqual(result.label, counts[1])
        tapPhotoImport(in: app)
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "label == %@", counts[2]), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        let retry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "retry.")).firstMatch
        reveal(retry, in: app)
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        attachScreenshot(name: "Partial-import-\(language)-largeText-\(largeText)")
        retry.tap()
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "label == %@", counts[3]), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launch()
        let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentDraft.")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.tap()
        let assets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "asset."))
        XCTAssertEqual(assets.count, 3)
        assets.firstMatch.tap()
        reveal(app.buttons["openSelectedPhoto"], in: app)
        app.buttons["openSelectedPhoto"].tap()
        XCTAssertTrue(app.images["originalPhoto"].waitForExistence(timeout: 5))
        app.buttons[language == "de" ? "Schließen" : "Close"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "deleteDraft.")).firstMatch.tap()
        let confirmation = app.buttons.matching(NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH %@)", language == "de" ? "Entwurf löschen" : "Delete draft", "deleteDraft.")).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()
        XCTAssertTrue(app.buttons["newCollage"].exists)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: recent)
        waitForExpectations(timeout: 5)
    }

    private func verifyNavigation(language: String, title: String, largeText: Bool = false) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_DE" : "en_US"]
        if largeText {
            app.launchArguments += ["--ui-testing-dark", "--ui-testing-large-text", "--ui-testing-largest-text"]
        } else {
            app.launchArguments += ["--ui-testing-light"]
        }
        app.launch()
        let create = app.buttons["newCollage"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        XCTAssertEqual(create.label, title)
        create.tap()
        let canvas = app.otherElements["canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let identity = canvas.value as? String
        XCTAssertNotNil(identity)
        XCTAssertTrue(toolChooser(in: app).isHittable)
        selectTool("photos", in: app)
        assertSelectedTool("photos", in: app)
        attachScreenshot(name: "Portrait-\(language)-largeText-\(largeText)")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String, identity)
        assertSelectedTool("photos", in: app)
        attachScreenshot(name: "Landscape-\(language)-largeText-\(largeText)")
        let inspector = app.buttons["toggleInspector"]
        let window = app.windows.firstMatch.frame
        if window.width >= 1000 && window.height >= 500 && !largeText {
            XCTAssertTrue(inspector.waitForExistence(timeout: 5))
            inspector.tap()
            XCTAssertFalse(toolChooser(in: app).exists)
            XCTAssertEqual(canvas.value as? String, identity)
            inspector.tap()
            XCTAssertTrue(toolChooser(in: app).waitForExistence(timeout: 5))
            assertSelectedTool("photos", in: app)
        } else {
            XCTAssertFalse(inspector.exists)
        }
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(toolChooser(in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String, identity)
        // Keep the native back button and its platform accessibility behavior.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertTrue(create.isHittable)
    }

    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
