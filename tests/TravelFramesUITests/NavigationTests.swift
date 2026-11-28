import XCTest
import UIKit

@MainActor
final class NavigationTests: XCTestCase {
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
        app.buttons["fromPhotos"].tap()
        app.buttons["testPicker.choose"].tap()
        let result = app.staticTexts["importResult"]
        expectation(for: NSPredicate(format: "label == %@", "1 Foto hinzugefügt"), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        app.buttons["fromPhotos"].tap()
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "label == %@", "2 Fotos hinzugefügt"), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        app.buttons["tool.layout"].tap()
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

    private func verifyImport(language: String, largeText: Bool = false) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-import", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_DE" : "en_US"]
        if largeText { app.launchArguments += ["--ui-testing-large-text", "--ui-testing-dark"] }
        let counts = language == "de" ? ["0 Fotos hinzugefügt", "1 Foto hinzugefügt", "2 Fotos hinzugefügt", "3 Fotos hinzugefügt"] : ["0 photos added", "1 photo added", "2 photos added", "3 photos added"]
        app.launch()
        app.buttons["newCollage"].tap()
        app.buttons["tool.photos"].tap()
        app.buttons["fromPhotos"].tap()
        app.buttons["testPicker.cancel"].tap()
        XCTAssertEqual(app.staticTexts["importResult"].label, counts[0])
        app.buttons["fromPhotos"].tap()
        app.buttons["testPicker.choose"].tap()
        let result = app.staticTexts["importResult"]
        expectation(for: NSPredicate(format: "label == %@", counts[1]), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        app.buttons["fromFiles"].tap()
        app.buttons["testPicker.cancel"].tap()
        XCTAssertEqual(result.label, counts[1])
        app.buttons["fromFiles"].tap()
        app.buttons["testPicker.choose"].tap()
        expectation(for: NSPredicate(format: "label == %@", counts[2]), evaluatedWith: result)
        waitForExpectations(timeout: 10)
        let retry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "retry.")).firstMatch
        for _ in 0..<5 where !retry.isHittable { app.scrollViews.firstMatch.swipeUp() }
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
            app.launchArguments += ["--ui-testing-dark", "--ui-testing-large-text"]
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
        XCTAssertTrue(app.buttons["tool.photos"].isHittable)
        app.buttons["tool.photos"].tap()
        XCTAssertTrue(app.buttons["tool.photos"].isSelected)
        attachScreenshot(name: "Portrait-\(language)-largeText-\(largeText)")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String, identity)
        XCTAssertTrue(app.buttons["tool.photos"].isSelected)
        attachScreenshot(name: "Landscape-\(language)-largeText-\(largeText)")
        let inspector = app.buttons["toggleInspector"]
        if UIDevice.current.userInterfaceIdiom == .pad && !largeText {
            XCTAssertTrue(inspector.waitForExistence(timeout: 5))
            inspector.tap()
            XCTAssertFalse(app.buttons["tool.photos"].exists)
            XCTAssertEqual(canvas.value as? String, identity)
            inspector.tap()
            XCTAssertTrue(app.buttons["tool.photos"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["tool.photos"].isSelected)
        }
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["tool.photos"].waitForExistence(timeout: 5))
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
