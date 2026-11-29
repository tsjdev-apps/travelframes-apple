import XCTest
import UIKit
import ImageIO
@testable import TravelFrames

@MainActor
final class DraftSessionTests: XCTestCase {
    func testAboutDestinationsMetadataAndRejectedMail() throws {
        XCTAssertEqual(ApplicationInformation.website.absoluteString, "https://www.tsjdev-apps.de")
        XCTAssertEqual(ApplicationInformation.linkedIn.absoluteString, "https://www.linkedin.com/in/thomassebastianjensen/")
        XCTAssertEqual(ApplicationInformation.social.absoluteString, "https://x.com/tsjdevapps")
        let url = try XCTUnwrap(ApplicationInformation.emailURL())
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "apps@tsjdev-apps.de")
        XCTAssertEqual(components.queryItems, [URLQueryItem(name: "subject", value: "TravelFrames Feedback")])
        XCTAssertEqual(ApplicationInformation.metadata("CFBundleVersion", from: ["CFBundleVersion": "42"]), "42")
        XCTAssertNil(ApplicationInformation.metadata("CFBundleVersion", from: [:]))
        XCTAssertNil(ApplicationInformation.metadata("CFBundleVersion", from: ["CFBundleVersion": "  "]))
        var failures = 0
        for accepted in [true, false] {
            ApplicationInformation.openEmail(using: { opened, completion in
                XCTAssertEqual(opened, url)
                completion(accepted)
            }, failed: { failures += 1 })
        }
        XCTAssertEqual(failures, 1)
    }

    func testCompiledLaunchAndIconResources() throws {
        XCTAssertNotNil(UIImage(named: "BrandMark"))
        let launch = UIStoryboard(name: "LaunchScreen", bundle: .main).instantiateInitialViewController()
        XCTAssertNotNil(launch?.view)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") as? String, "LaunchScreen")
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
        XCTAssertEqual(primary["CFBundleIconName"] as? String, "AppIcon")
        XCTAssertNotNil(ApplicationInformation.metadata("CFBundleShortVersionString"))
        XCTAssertNotNil(ApplicationInformation.metadata("CFBundleVersion"))
    }

    func testDraftLifecycleRejectsDuplicateCreationAndResetsOnNextDraft() async {
        var allocated = 0
        let identities = [
            UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        ]
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = DraftSession(store: DraftStore(root: root)) {
            allocated += 1
            return identities[allocated - 1]
        }
        XCTAssertNil(session.activeDraft)
        await session.createDraft()
        let first = session.activeDraft
        await session.createDraft()
        XCTAssertEqual(allocated, 1)
        XCTAssertEqual(session.activeDraft, first)
        session.selectedTool = .photos
        for size in [(375.0, 667.0), (1194.0, 834.0), (744.0, 500.0)] {
            _ = EditorPresentation.usesInspector(width: size.0, height: size.1, accessibilityText: false)
            XCTAssertEqual(session.activeDraft, first)
            XCTAssertEqual(session.selectedTool, .photos)
        }
        session.closeDraft()
        XCTAssertNil(session.activeDraft)
        await session.createDraft()
        XCTAssertEqual(allocated, 2)
        XCTAssertNotEqual(session.activeDraft, first)
        XCTAssertEqual(session.selectedTool, .layout)
    }

    func testInspectorProtectsNarrowShallowAndAccessibilityLayouts() {
        XCTAssertFalse(EditorPresentation.usesInspector(width: 375, height: 667, accessibilityText: false))
        XCTAssertFalse(EditorPresentation.usesInspector(width: 744, height: 1133, accessibilityText: false))
        XCTAssertFalse(EditorPresentation.usesInspector(width: 1100, height: 400, accessibilityText: false))
        XCTAssertFalse(EditorPresentation.usesInspector(width: 1194, height: 834, accessibilityText: true))
        XCTAssertTrue(EditorPresentation.usesInspector(width: 1133, height: 744, accessibilityText: false))
    }

    func testCompiledWorkSurfacesAndAccentStayOpaqueInBothAppearances() throws {
        for appearance in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: appearance)
            for name in ["Workspace", "ToolSurface", "Canvas", "AccentColor"] {
                let color = try XCTUnwrap(UIColor(named: name)).resolvedColor(with: traits)
                XCTAssertEqual(color.cgColor.alpha, 1, accuracy: 0.001, "\(name) must remain visible")
            }
            let workspace = try XCTUnwrap(UIColor(named: "Workspace")).resolvedColor(with: traits)
            let canvas = try XCTUnwrap(UIColor(named: "Canvas")).resolvedColor(with: traits)
            XCTAssertNotEqual(workspace, canvas)
        }
    }
}

@MainActor
final class PhotoImportTests: XCTestCase {
    private var home: URL!
    private var sources: URL!
    private var store: DraftStore!

    override func setUp() async throws {
        try await MainActor.run {
        home = URL.temporaryDirectory.appending(path: UUID().uuidString)
        sources = home.appending(path: "provider")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        store = DraftStore(root: home.appending(path: "drafts"))
        }
    }
    override func tearDown() async throws {
        try await MainActor.run { try FileManager.default.removeItem(at: home) }
    }

    private func fixture(_ name: String, type: String = "public.jpeg", orientation: Int = 1, blue: Bool = false) throws -> URL {
        let url = sources.appending(path: name)
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor((blue ? UIColor.blue : UIColor.white).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        context.setFillColor(UIColor.red.cgColor)
        context.fill(CGRect(x: 0, y: 70, width: 120, height: 10))
        let image = try XCTUnwrap(context.makeImage())
        let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(writer, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        return url
    }

    func testCropSwapStyleReplacementAndLegacyReopening() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let source = try fixture("editing.jpg")
        for _ in 0..<3 { await session.importSelections([.file(source)], draftID: id) }
        await session.chooseLayout("three.top.v1", draftID: id)
        let initial = try XCTUnwrap(session.activeDraft)
        let ids = try XCTUnwrap(initial.layout?.assetIDs)
        session.setCrop(PhotoCrop(x: 0.7, y: 0.6, zoom: 2, manual: true), assetID: ids[0])
        let moved = try XCTUnwrap(session.activeDraft)
        XCTAssertNotEqual(moved.crop(for: ids[0]), initial.crop(for: ids[0]))
        XCTAssertEqual(moved.crop(for: ids[1]), initial.crop(for: ids[1]))
        XCTAssertEqual(moved.crop(for: ids[2]), initial.crop(for: ids[2]))
        session.resetCrop(assetID: ids[0])
        XCTAssertEqual(session.activeDraft?.crop(for: ids[0]), PhotoCrop())
        session.setCrop(PhotoCrop(x: 0.7, y: 0.6, zoom: 2, manual: true), assetID: ids[0])
        session.swap(ids[0], ids[1]) // Different destination aspects.
        session.swap(ids[2], ids[2]) // Cancel by choosing the original.
        XCTAssertEqual(session.activeDraft?.layout?.assetIDs, [ids[1], ids[0], ids[2]])
        XCTAssertEqual(session.activeDraft?.crop(for: ids[0]).zoom, 2)
        session.edit { $0.style = CollageStyle(spacing: 20, margin: 30, radius: 70, background: .ocean) }
        await session.flushEdits()
        let edited = try XCTUnwrap(session.activeDraft)
        let reopened = try await store.loadAll().first
        XCTAssertEqual(reopened?.layout, edited.layout)
        XCTAssertEqual(reopened?.crops, edited.crops)
        XCTAssertEqual(reopened?.style, edited.style)
        XCTAssertNotNil(reopened?.renderComposition)
        await session.replace([], assetID: ids[0], draftID: id)
        XCTAssertEqual(session.activeDraft, edited)
        await session.replace([ImportSelection(displayName: "Bad", source: .files) { throw ImportFailure.unavailable }], assetID: ids[0], draftID: id)
        XCTAssertEqual(session.activeDraft, edited)
        // Remove optional Phase 4 fields to exercise the actual Phase 3 manifest path.
        let manifest = store.directory(id).appending(path: "draft.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
        json.removeValue(forKey: "style"); json.removeValue(forKey: "crops")
        try JSONSerialization.data(withJSONObject: json).write(to: manifest)
        let legacy = try await store.loadAll().first
        XCTAssertEqual(legacy?.layout, edited.layout)
        XCTAssertEqual(legacy?.resolvedStyle, CollageStyle())
        XCTAssertTrue(legacy?.renderComposition?.cells.allSatisfy { $0.crop == PhotoCrop() } == true)
    }

    func testReplacementAtCapacityStagesBeforePublicationAndCleansOwnedBytes() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let source = try fixture("six.jpg")
        for _ in 0..<6 { await session.importSelections([.file(source)], draftID: id) }
        let initial = try XCTUnwrap(session.activeDraft)
        let target = try XCTUnwrap(initial.assets.first)
        session.setCrop(PhotoCrop(x: 0.6, y: 0.6, zoom: 3, manual: true), assetID: target.id)
        await session.flushEdits()
        let before = try XCTUnwrap(session.activeDraft)
        let invalid = sources.appending(path: "invalid.jpg")
        try Data("invalid".utf8).write(to: invalid)
        await session.replace([.file(invalid)], assetID: target.id, draftID: id)
        XCTAssertEqual(session.activeDraft, before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.originalURL(target, draftID: id).path))
        let replacement = try fixture("new.jpg", orientation: 6)
        let failing = DraftStore(root: home.appending(path: "drafts"), beforeManifest: { throw ImportFailure.storage })
        let failedReplacement = DraftSession(store: failing, analyzer: nil)
        failedReplacement.open(before)
        await failedReplacement.replace([.file(replacement)], assetID: target.id, draftID: id)
        XCTAssertEqual(failedReplacement.activeDraft, before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.originalURL(target, draftID: id).path))
        await session.replace([.file(replacement)], assetID: target.id, draftID: id)
        let after = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(after.assets.count, 6)
        XCTAssertEqual(after.remainingCapacity, 0)
        XCTAssertEqual(after.style, before.style)
        XCTAssertEqual(after.layout?.templateID, before.layout?.templateID)
        XCTAssertEqual(after.assets.dropFirst(), before.assets.dropFirst())
        XCTAssertEqual(after.crop(for: after.assets[0].id), PhotoCrop())
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.originalURL(target, draftID: id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        let reopened = try await store.loadAll().first
        XCTAssertEqual(reopened?.layout, after.layout)
        XCTAssertEqual(reopened?.crops, after.crops)
    }

    func testFailedEditSaveRetainsVisibleStateAndCloseFlushesLatestEdit() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let failing = DraftStore(root: home.appending(path: "drafts"), beforeManifest: { throw ImportFailure.storage })
        let failedSession = DraftSession(store: failing, analyzer: nil)
        failedSession.open(try XCTUnwrap(session.activeDraft))
        failedSession.edit { $0.style = CollageStyle(spacing: 27, background: .charcoal) }
        await failedSession.flushEdits()
        XCTAssertEqual(failedSession.activeDraft?.resolvedStyle.spacing, 27)
        XCTAssertTrue(failedSession.hasUnsavedEdits)
        XCTAssertNotNil(failedSession.errorMessage)
        await failedSession.refresh()
        XCTAssertEqual(failedSession.recentDrafts.first?.resolvedStyle.spacing, 27)
        for value in 1...20 { session.edit({ $0.style = CollageStyle(spacing: Double(value)) }, completed: value % 2 == 1) }
        session.closeDraft()
        await session.flushEdits()
        let reopened = try await store.loadAll().first { $0.id == id }
        XCTAssertEqual(reopened?.resolvedStyle.spacing, 20)
    }

    func testLayoutPersistsThroughProductionStoreAndCountChanges() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let source = try fixture("layout.jpg")
        for _ in 0..<3 {
            await session.importSelections([ImportSelection(displayName: "Photo", source: .files) {
                ImportRepresentation(url: source, temporary: false)
            }], draftID: id)
        }
        let draft = try XCTUnwrap(session.activeDraft)
        let selected = try XCTUnwrap(CollageLayout.suggestions(assets: draft.assets, ratio: .portrait).last)
        await session.chooseLayout(selected.id, draftID: id)
        for ratio in [CanvasRatio.square, .story] {
            await session.chooseLayout(ratio: ratio, draftID: id)
            let reopened = try await store.loadAll().first
            XCTAssertEqual(reopened?.layout, selected.selection)
            XCTAssertEqual(reopened?.ratio, ratio)
        }
        await session.importSelections([], draftID: id)
        XCTAssertEqual(session.activeDraft?.layout, selected.selection)
        await session.importSelections([ImportSelection(displayName: "Fourth", source: .files) {
            ImportRepresentation(url: source, temporary: false)
        }], draftID: id)
        let changed = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(changed.layout?.assetIDs.count, 4)
        XCTAssertEqual(Set(changed.layout?.assetIDs ?? []), Set(changed.assets.map(\.id)))
        let reloaded = try await store.loadAll().first
        XCTAssertEqual(reloaded?.layout, changed.layout)
    }

    func testMixedSourcesExpireAndReopenFullSizeWithUprightRegeneratedThumbnail() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let draftID = try XCTUnwrap(session.activeDraft?.id)
        let heic = try fixture("portrait.heic", type: "public.heic", orientation: 6)
        let jpeg = try fixture("camera.jpg")
        await session.importSelections([ImportSelection.photo(try XCTUnwrap(NSItemProvider(contentsOf: heic)), fallback: "portrait.heic")], draftID: draftID)
        let firstID = try XCTUnwrap(session.activeDraft?.assets.first?.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.originalURL(try XCTUnwrap(session.activeDraft?.assets.first), draftID: draftID).path))
        await session.importSelections([.file(jpeg)], draftID: draftID)
        let before = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(before.assets.count, 2)
        XCTAssertEqual(before.assets.first?.id, firstID)
        XCTAssertEqual(before.assets.first?.displayedWidth, 80)
        XCTAssertEqual(before.assets.first?.displayedHeight, 120)
        try FileManager.default.removeItem(at: sources)
        try FileManager.default.removeItem(at: store.thumbnailURL(firstID, draftID: draftID))
        let reopenedStore = DraftStore(root: home.appending(path: "drafts"))
        let reopened = try await reopenedStore.loadAll()
        let draft = try XCTUnwrap(reopened.first)
        XCTAssertEqual(draft.assets, before.assets)
        for asset in draft.assets {
            let imageSource = try XCTUnwrap(CGImageSourceCreateWithURL(reopenedStore.originalURL(asset, draftID: draftID) as CFURL, nil))
            let full = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            XCTAssertEqual(full.width, 120)
            XCTAssertEqual(full.height, 80)
        }
        let thumbnail = try XCTUnwrap(UIImage(contentsOfFile: store.thumbnailURL(firstID, draftID: draftID).path))
        XCTAssertLessThan(thumbnail.size.width, thumbnail.size.height)
        XCTAssertEqual(thumbnail.imageOrientation, .up)
    }

    func testPartialFailureRetryDuplicateNamesCancellationAndCapacity() async throws {
        let first = try fixture("first.jpg")
        let second = try fixture("second.jpg", blue: true)
        let broken = sources.appending(path: "truncated.png")
        let validPNG = try fixture("valid.png", type: "public.png")
        try Data(contentsOf: validPNG).prefix(40).write(to: broken)
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([
            ImportSelection(displayName: "IMG_0001.JPG", source: .files) { ImportRepresentation(url: first) },
            .file(broken),
            ImportSelection(displayName: "IMG_0001.JPG", source: .files) { ImportRepresentation(url: second) }
        ], draftID: id)
        let partial = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(partial.assets.count, 2)
        XCTAssertEqual(partial.items[1].failure, .invalidImage)
        XCTAssertEqual(partial.items[0].displayName, partial.items[2].displayName)
        XCTAssertNotEqual(partial.assets[0].id, partial.assets[1].id)
        XCTAssertNotEqual(try Data(contentsOf: store.originalURL(partial.assets[0], draftID: id)), try Data(contentsOf: store.originalURL(partial.assets[1], draftID: id)))
        let bytesBeforeCancel = try Data(contentsOf: store.directory(id).appending(path: "draft.json"))
        await session.importSelections([], draftID: id)
        XCTAssertEqual(try Data(contentsOf: store.directory(id).appending(path: "draft.json")), bytesBeforeCancel)
        await session.importSelections([ImportSelection(displayName: "Recovered Photos image", source: .photos) { ImportRepresentation(url: validPNG) }], draftID: id, retryID: partial.items[1].id)
        let retried = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(retried.items.map(\.id), partial.items.map(\.id))
        XCTAssertEqual(retried.assets.count, 3)
        XCTAssertEqual(retried.items[1].source, .photos)
        XCTAssertEqual(retried.items[1].displayName, "Recovered Photos image")
        XCTAssertEqual(retried.assets[0], partial.assets[0])
        // A repeated retry callback cannot duplicate a completed item.
        await session.importSelections([.file(validPNG)], draftID: id, retryID: partial.items[1].id)
        XCTAssertEqual(session.activeDraft?.assets.count, 3)
        await session.importSelections(Array(repeating: .file(first), count: 4), draftID: id)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(session.activeDraft?.items.count, 3)
    }

    func testInterruptedCopyAndRetryPreserveEarlierItemsAndDeleteIsIsolated() async throws {
        let image = try fixture("source.jpg")
        let missing = sources.appending(path: "missing.jpg")
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([.file(image), .file(missing), .file(image)], draftID: id)
        let partial = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(partial.assets.count, 2)
        XCTAssertNotNil(partial.items[1].failure)
        try FileManager.default.copyItem(at: image, to: missing)
        await session.importSelections([.file(missing)], draftID: id, retryID: partial.items[1].id)
        XCTAssertEqual(session.activeDraft?.assets.count, 3)
        XCTAssertEqual(session.activeDraft?.items.map(\.id), partial.items.map(\.id))
        session.closeDraft()
        await session.createDraft()
        let secondID = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([.file(image)], draftID: secondID)
        let secondAsset = try XCTUnwrap(session.activeDraft?.assets.first)
        await session.delete(id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory(id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.originalURL(secondAsset, draftID: secondID).path))
        let remaining = try await store.loadAll()
        XCTAssertEqual(remaining.map(\.id), [secondID])
        do {
            _ = try await store.importFile(image, itemID: partial.items[1].id, draftID: id)
            XCTFail("A late callback must not resurrect the deleted draft")
        } catch {}
    }

    func testRecoveryAtCopyBeforeManifestAndPendingBatch() async throws {
        let image = try fixture("source.jpg")
        let draft = try await store.create(UUID())
        let queued = try await store.enqueue([("source.jpg", .files)], draftID: draft.id)
        let itemID = queued.items[0].id
        // Deliberate process-interruption point: finalized original exists, manifest still pending.
        let orphan = store.directory(draft.id).appending(path: "originals/\(itemID.uuidString)")
        try FileManager.default.copyItem(at: image, to: orphan)
        let staging = store.directory(draft.id).appending(path: "originals/abandoned.staging")
        try Data([1, 2]).write(to: staging)
        let reopened = try await DraftStore(root: home.appending(path: "drafts")).loadAll()
        XCTAssertEqual(reopened.first?.items.first?.failure, .interrupted)
        XCTAssertNil(reopened.first?.items.first?.asset)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
    }

    func testEmptyAndNonImageSelectionsAndIncompleteDraftReopening() async throws {
        let empty = sources.appending(path: "empty.jpg")
        let text = sources.appending(path: "notes.txt")
        try Data().write(to: empty)
        try Data("travel notes".utf8).write(to: text)
        let image = try fixture("valid.jpg")
        let folder = sources.appending(path: "folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = sources.appending(path: "link.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: image)
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let emptyDrafts = try await store.loadAll()
        XCTAssertEqual(emptyDrafts.first?.items.count, 0)
        await session.importSelections([.file(empty), .file(text), .file(folder), .file(link)], draftID: id)
        XCTAssertEqual(session.activeDraft?.items.compactMap(\.failure), Array(repeating: .invalidImage, count: 4))
        await session.importSelections([.file(image)], draftID: id)
        let reopened = try await store.loadAll()
        XCTAssertEqual(reopened.first?.assets.count, 1)
        XCTAssertEqual(reopened.first?.items.count, 5)
    }

    func testDeletingWhileProviderIsSuspendedIgnoresLateSessionUpdate() async throws {
        let image = try fixture("valid.jpg")
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let gate = TransferGate()
        let selection = ImportSelection(displayName: "valid.jpg", source: .photos) {
            await gate.pause()
            return ImportRepresentation(url: image)
        }
        let transfer = Task { await session.importSelections([selection], draftID: id) }
        await gate.waitForStart()
        await session.delete(id)
        await gate.release()
        await transfer.value
        XCTAssertNil(session.activeDraft)
        XCTAssertTrue(session.recentDrafts.isEmpty)
        XCTAssertNil(session.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory(id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
    }

    func testManifestWriteFailureDoesNotPublishOriginal() async throws {
        let image = try fixture("source.jpg")
        let failingStore = DraftStore(root: home.appending(path: "drafts"), beforeManifest: { throw ImportFailure.storage })
        let session = DraftSession(store: failingStore, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([.file(image)], draftID: id)
        XCTAssertEqual(session.activeDraft?.items.first?.failure, .storage)
        XCTAssertEqual(session.activeDraft?.assets.count, 0)
        let files = try FileManager.default.contentsOfDirectory(atPath: failingStore.directory(id).appending(path: "originals").path)
        XCTAssertTrue(files.isEmpty)
    }
}

private actor TransferGate {
    private var started = false
    private var waiting: CheckedContinuation<Void, Never>?
    private var transfer: CheckedContinuation<Void, Never>?
    func pause() async {
        started = true
        waiting?.resume()
        waiting = nil
        await withCheckedContinuation { transfer = $0 }
    }
    func waitForStart() async {
        if !started { await withCheckedContinuation { waiting = $0 } }
    }
    func release() { transfer?.resume(); transfer = nil }
}

@MainActor
final class CollageLayoutTests: XCTestCase {
    private func assets(_ count: Int) -> [PhotoAsset] {
        (0..<count).map { index in
            PhotoAsset(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
                       original: "unused", pixelWidth: [4000, 3000, 2000][index % 3],
                       pixelHeight: 2000, orientation: index % 3 == 1 ? 6 : 1)
        }
    }

    func testFullCountRatioMatrixCoverageAndDeterministicRanking() throws {
        for count in 2...6 {
            for ratio in CanvasRatio.allCases {
                let photos = assets(count)
                let suggestions = CollageLayout.suggestions(assets: photos, ratio: ratio)
                XCTAssertTrue((2...3).contains(suggestions.count))
                XCTAssertEqual(suggestions, CollageLayout.suggestions(assets: photos, ratio: ratio))
                XCTAssertEqual(Set(suggestions.map(\.frames)).count, suggestions.count)
                for suggestion in suggestions {
                    XCTAssertEqual(suggestion.frames.count, count)
                    XCTAssertEqual(suggestion.assetIDs.count, count)
                    XCTAssertEqual(Set(suggestion.assetIDs), Set(photos.map(\.id)))
                    var area = 0.0
                    for (index, frame) in suggestion.frames.enumerated() {
                        XCTAssertTrue([frame.x, frame.y, frame.width, frame.height].allSatisfy(\.isFinite))
                        XCTAssertGreaterThan(frame.width, 0); XCTAssertGreaterThan(frame.height, 0)
                        XCTAssertGreaterThanOrEqual(frame.x, 0); XCTAssertGreaterThanOrEqual(frame.y, 0)
                        XCTAssertLessThanOrEqual(frame.x + frame.width, 1 + 1e-10)
                        XCTAssertLessThanOrEqual(frame.y + frame.height, 1 + 1e-10)
                        area += frame.width * frame.height
                        for other in suggestion.frames.dropFirst(index + 1) {
                            let overlap = max(0, min(frame.x + frame.width, other.x + other.width) - max(frame.x, other.x))
                                * max(0, min(frame.y + frame.height, other.y + other.height) - max(frame.y, other.y))
                            XCTAssertEqual(overlap, 0, accuracy: 1e-10)
                        }
                    }
                    XCTAssertEqual(area, 1, accuracy: 1e-10)
                }
            }
        }
    }

    func testCropOrientationRankingAndSharedReferenceEdges() throws {
        let crop = try XCTUnwrap(CollageLayout.crop(source: CGSize(width: 4000, height: 3000), frame: CGSize(width: 200, height: 200)))
        XCTAssertEqual(crop, CGRect(x: 500, y: 0, width: 3000, height: 3000))
        // A circle's x/y scale stays equal under this uniform crop.
        XCTAssertEqual(200 / crop.width, 200 / crop.height)
        XCTAssertNil(CollageLayout.crop(source: .zero, frame: CGSize(width: 100, height: 100)))
        XCTAssertEqual(CollageLayout.retainedFraction(sourceAspect: 2, frameAspect: 0.5), 0.25)
        let photos = assets(3)
        XCTAssertEqual(photos[1].displayedWidth, 2000)
        XCTAssertEqual(photos[1].displayedHeight, 3000)
        let rotated = PhotoAsset(id: UUID(), original: "", pixelWidth: 4000, pixelHeight: 2000, orientation: 6)
        XCTAssertEqual(rotated.displayedWidth, 2000); XCTAssertEqual(rotated.displayedHeight, 4000)
        let top = try XCTUnwrap(CollageLayout.suggestions(assets: photos, ratio: .portrait).first { $0.id == "three.top.v1" })
        XCTAssertEqual(top.assetIDs.first, photos[0].id)
        let size = CGSize(width: 1080, height: 1350)
        XCTAssertEqual(top.frames[0].rect(in: size).maxY, 810)
        XCTAssertEqual(top.frames[1].rect(in: size).minY, 810)
        XCTAssertEqual(CollageLayout.retainedFraction(sourceAspect: 1, frameAspect: CanvasRatio.portrait.aspect), 0.8)
    }

    func testSelectionSurvivesRatiosLegacyAndDamagedAssignments() throws {
        var draft = CollageDraft(id: UUID(), items: assets(3).map {
            ImportItem(id: $0.id, displayName: "Fixture", source: .photos, asset: $0)
        })
        draft.reconcileLayout()
        let selected = try XCTUnwrap(CollageLayout.suggestions(assets: draft.assets, ratio: draft.ratio).last)
        draft.layout = selected.selection
        for ratio in [CanvasRatio.portrait, .square, .story, .portrait] {
            draft.canvasRatio = ratio; draft.reconcileLayout()
            draft = try JSONDecoder().decode(CollageDraft.self, from: JSONEncoder().encode(draft))
            XCTAssertEqual(draft.layout, selected.selection)
            XCTAssertEqual(draft.ratio, ratio)
        }
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        json.removeValue(forKey: "layout"); json.removeValue(forKey: "canvasRatio")
        var legacy = try JSONDecoder().decode(CollageDraft.self, from: JSONSerialization.data(withJSONObject: json))
        legacy.reconcileLayout()
        XCTAssertEqual(Set(try XCTUnwrap(legacy.layout).assetIDs), Set(draft.assets.map(\.id)))
        legacy.layout = LayoutSelection(templateID: "retired", assetIDs: [])
        legacy.reconcileLayout()
        XCTAssertNotNil(legacy.composition)
        let fourth = assets(4)[3]
        legacy.items.append(ImportItem(id: fourth.id, displayName: "Fourth", source: .files, asset: fourth))
        legacy.reconcileLayout()
        XCTAssertEqual(legacy.layout?.assetIDs.count, 4)
        legacy.items = Array(legacy.items.prefix(1)); legacy.reconcileLayout()
        XCTAssertNil(legacy.layout)
    }
}

@MainActor
final class CropAndStyleTests: XCTestCase {
    func testCustomColorEncodingValidationAndLegacyColors() throws {
        for old in CanvasBackground.allCases {
            let encoded = try JSONEncoder().encode(old)
            XCTAssertEqual(try JSONDecoder().decode(CanvasBackground.self, from: encoded), old)
        }
        let color = try XCTUnwrap(CanvasBackground(hex: "  #2f6bff "))
        XCTAssertEqual(color.hex, "#2F6BFF")
        XCTAssertEqual(color.rgb.0, 47.0 / 255)
        XCTAssertEqual(color.rgb.1, 107.0 / 255)
        XCTAssertEqual(color.rgb.2, 1)
        let style = CollageStyle(spacing: 80, margin: 80, radius: 100, background: color)
        XCTAssertEqual(try JSONDecoder().decode(CollageStyle.self, from: JSONEncoder().encode(style)), style)
        for invalid in ["", "#123", "#12345678", "#GG0000", "12345Z", "１２３４５６"] {
            XCTAssertNil(CanvasBackground(hex: invalid))
        }
        XCTAssertEqual(CanvasBackground(red: 1, green: 0.5, blue: -1).hex, "#FF8000")
        XCTAssertEqual(CanvasBackground(red: .nan, green: .infinity, blue: 1).hex, "#0000FF")
    }

    func testEqualSpacingAndMarginUseTheSameDocumentScale() {
        let canvas = CGSize(width: 1080, height: 1350)
        let style = CollageStyle(spacing: 60, margin: 60)
        let frames = CollageLayout.templates(count: 3)[0].frames
        let top = style.rect(frames[0], in: canvas)
        let left = style.rect(frames[1], in: canvas)
        let right = style.rect(frames[2], in: canvas)
        XCTAssertEqual(top.minX, 64.8, accuracy: 0.001)
        XCTAssertEqual(left.minY - top.maxY, 64.8, accuracy: 0.001)
        XCTAssertEqual(right.minX - left.maxX, 64.8, accuracy: 0.001)
    }

    func testSourceCoordinatesOverscrollZoomOutAndPortraitTarget() throws {
        let source = CGSize(width: 4000, height: 3000)
        for frame in [CGSize(width: 1000, height: 1000), CGSize(width: 800, height: 1200)] {
            let base = try XCTUnwrap(PhotoCrop().visibleRect(source: source, frame: frame))
            XCTAssertEqual(base.height, 3000, accuracy: 0.001)
            let zoom = PhotoCrop(x: 0.5, y: 0.5, zoom: 2, manual: true)
            let zoomed = try XCTUnwrap(zoom.visibleRect(source: source, frame: frame))
            XCTAssertEqual(zoomed.height, 1500, accuracy: 0.001)
            XCTAssertEqual(zoomed.width, frame.width / frame.height * 1500, accuracy: 0.001)
            let corner = zoom.panned(translation: CGSize(width: 99999, height: -99999), source: source, frame: frame)
            let rect = try XCTUnwrap(corner.visibleRect(source: source, frame: frame))
            XCTAssertEqual(rect.minX, 0, accuracy: 0.001)
            XCTAssertEqual(rect.maxY, source.height, accuracy: 0.001)
            var out = corner; out.zoom = 1
            let bounded = try XCTUnwrap(out.visibleRect(source: source, frame: frame))
            XCTAssertGreaterThanOrEqual(bounded.minX, 0)
            XCTAssertLessThanOrEqual(bounded.maxX, source.width)
            XCTAssertEqual(bounded.minY, 0, accuracy: 0.001)
            XCTAssertEqual(bounded.maxY, source.height, accuracy: 0.001)
            XCTAssertEqual(PhotoCrop().visibleRect(source: source, frame: frame), base)
        }
        XCTAssertEqual(PhotoCrop(x: .nan, y: .infinity, zoom: -5).clamped(source: source, frame: CGSize(width: 100, height: 100)), PhotoCrop())
    }

    func testSpacingMarginAndRadiusAtEveryRatioAndTemplate() throws {
        for count in 2...6 {
            for template in CollageLayout.templates(count: count) {
                for ratio in CanvasRatio.allCases {
                    let canvas = CGSize(width: 1000, height: 1000 / ratio.aspect)
                    for frame in template.frames {
                        XCTAssertEqual(CollageStyle().rect(frame, in: canvas), frame.rect(in: canvas))
                        let style = CollageStyle(spacing: 80, margin: 80, radius: 100)
                        let rect = style.rect(frame, in: canvas)
                        XCTAssertGreaterThan(rect.width, 0)
                        XCTAssertGreaterThan(rect.height, 0)
                        XCTAssertLessThanOrEqual(style.cornerRadius(in: rect, canvas: canvas), min(rect.width, rect.height) / 2)
                    }
                }
            }
        }
        let frames = CollageLayout.templates(count: 3)[0].frames
        let canvas = CGSize(width: 1000, height: 1250)
        for margin in [0.0, 60] {
            for gap in [0.0, 24] {
                let style = CollageStyle(spacing: gap, margin: margin)
                let top = style.rect(frames[0], in: canvas)
                let left = style.rect(frames[1], in: canvas)
                let right = style.rect(frames[2], in: canvas)
                XCTAssertEqual(left.minY - top.maxY, gap, accuracy: 1e-9)
                XCTAssertEqual(right.minX - left.maxX, gap, accuracy: 1e-9)
                XCTAssertEqual(top.minX, margin, accuracy: 1e-9)
                XCTAssertEqual(right.maxX, canvas.width - margin, accuracy: 1e-9)
            }
        }
        let partial = try JSONDecoder().decode(CollageStyle.self, from: Data("{\"spacing\": 99, \"background\": \"unknown\"}".utf8))
        XCTAssertEqual(partial.spacing, 80)
        XCTAssertEqual(partial.margin, 0)
        XCTAssertEqual(partial.background, .ivory)
    }
}


private actor CropGate: CropAnalyzing {
    private var received = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var completion: CheckedContinuation<CropSubject?, Never>?
    func subject(at url: URL) async throws -> CropSubject? {
        // Only block the first source; later sources receive a centered fallback.
        if received { return nil }
        received = true
        return await withCheckedContinuation { continuation in
            completion = continuation
            waiter?.resume(); waiter = nil
        }
    }
    func waitForRequest() async {
        if !received { await withCheckedContinuation { waiter = $0 } }
    }
    func release(_ subject: CropSubject?) { completion?.resume(returning: subject); completion = nil }
}

@MainActor
final class SmartCropTests: XCTestCase {
    private let face = CGRect(x: 0.70, y: 0.64, width: 0.20, height: 0.24)

    func testCoordinateConversionSelectionAndMinimalContainment() throws {
        let subject = try XCTUnwrap(CropSubject.vision(face))
        XCTAssertEqual(subject.bounds.minX, 0.70, accuracy: 1e-9)
        XCTAssertEqual(subject.bounds.minY, 0.12, accuracy: 1e-9)
        XCTAssertEqual(subject.bounds.midY, 0.24, accuracy: 1e-9)
        let source = CGSize(width: 4000, height: 3000)
        let square = CGSize(width: 1000, height: 1000)
        let crop = subject.crop(source: source, frame: square)
        let rect = try XCTUnwrap(crop.visibleRect(source: source, frame: square))
        XCTAssertEqual(rect.minX / 4000, 0.15, accuracy: 1e-9)
        XCTAssertEqual(rect.maxX / 4000, 0.90, accuracy: 1e-9)
        XCTAssertEqual(crop.zoom, 1)
        XCTAssertEqual(crop.y, 0.5)
        let left = CGRect(x: 0.02, y: 0.75, width: 0.1, height: 0.1)
        let bottom = CGRect(x: 0.8, y: 0.02, width: 0.1, height: 0.1)
        XCTAssertEqual(CropSubject.vision(left)?.bounds.minY ?? -1, 0.15, accuracy: 1e-9)
        XCTAssertEqual(CropSubject.vision(bottom)?.bounds.maxY ?? -1, 0.98, accuracy: 1e-9)
        XCTAssertEqual(CropSubject.select(faces: [(left, 0.9), (face, 0.9)], saliency: []), subject)
        XCTAssertEqual(CropSubject.select(faces: [(face, 0.1)], saliency: [(left, 0.9)]), CropSubject.vision(left))
        XCTAssertEqual(CropSubject.select(faces: [(bottom, 0.9), (left, 0.9)], saliency: []), CropSubject.vision(left))
        XCTAssertNil(CropSubject.select(faces: [], saliency: []))
        XCTAssertNil(CropSubject.vision(CGRect(x: -1, y: 0, width: 1, height: 1)))
        let wide = try XCTUnwrap(CropSubject.vision(CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.5)))
        let narrow = CGSize(width: 9, height: 16)
        let best = wide.crop(source: source, frame: narrow)
        let bounds = try XCTUnwrap(best.visibleRect(source: source, frame: narrow))
        XCTAssertEqual(best.zoom, 1)
        XCTAssertEqual(bounds.midX, 2000, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(bounds.minX, 0)
        XCTAssertLessThanOrEqual(bounds.maxX, 4000)
    }

    private func storedDraft(_ store: DraftStore) async throws -> CollageDraft {
        var draft = try await store.create(UUID())
        // Synthetic subject evidence is separate from production and requires no face photo.
        let url = store.directory(draft.id).appending(path: "fixture.png")
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300))
        let data = renderer.pngData { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            UIColor.red.setFill(); context.fill(CGRect(x: 280, y: 36, width: 80, height: 72))
        }
        try data.write(to: url)
        draft = try await store.enqueue((0..<3).map { ("Fixture \($0)", ImportSource.files) }, draftID: draft.id)
        for item in draft.items { draft = try await store.importFile(url, itemID: item.id, draftID: draft.id) }
        return draft
    }

    func testDelayedResultCannotOverrideManualCropAndRelaunch() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DraftStore(root: root), gate = CropGate()
        let draft = try await storedDraft(store)
        let session = DraftSession(store: store, analyzer: gate)
        session.open(draft)
        await gate.waitForRequest()
        let id = draft.assets[0].id
        // Even a gesture returning exactly to center claims ownership.
        session.setCrop(PhotoCrop().panned(translation: .zero, source: CGSize(width: 400, height: 300), frame: CGSize(width: 100, height: 100)), assetID: id)
        await session.flushEdits()
        let manual = try XCTUnwrap(session.activeDraft?.crop(for: id))
        let snapshot = try XCTUnwrap(session.activeDraft?.renderComposition)
        await gate.release(CropSubject.vision(face))
        await session.finishAnalysis()
        await session.flushEdits()
        XCTAssertEqual(session.activeDraft?.crop(for: id), manual)
        XCTAssertEqual(snapshot.cells.first(where: { $0.asset.id == id })?.crop, manual)
        session.closeDraft()
        let reopened = try await store.loadAll().first
        XCTAssertEqual(reopened?.crop(for: id), manual)
        session.open(try XCTUnwrap(reopened))
        await session.finishAnalysis()
        XCTAssertEqual(session.activeDraft?.crop(for: id), manual)
        session.closeDraft()
    }

    func testReplacementAndClosureInvalidateBlockedResults() async throws {
        for closing in [false, true] {
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let store = DraftStore(root: root), gate = CropGate()
            let draft = try await storedDraft(store)
            let session = DraftSession(store: store, analyzer: gate)
            session.open(draft)
            await gate.waitForRequest()
            let blockedRequest = session.analysisTask
            if closing {
                session.closeDraft()
                session.open(draft)
                await session.finishAnalysis()
                await session.flushEdits()
            } else {
                await session.replace([.file(store.originalURL(draft.assets[1], draftID: draft.id))], assetID: draft.assets[0].id, draftID: draft.id)
            }
            let before = session.activeDraft
            await gate.release(CropSubject.vision(face))
            await blockedRequest?.value
            await session.finishAnalysis()
            await session.flushEdits()
            if closing {
                XCTAssertEqual(session.activeDraft, before)
                let saved = try await store.loadAll().first
                XCTAssertEqual(saved?.crops, before?.crops)
            } else {
                let replacement = try XCTUnwrap(before?.assets.first)
                XCTAssertNotEqual(replacement.id, draft.assets[0].id)
                XCTAssertEqual(session.activeDraft?.crop(for: replacement.id).x, 0.5)
            }
            session.closeDraft()
        }
    }

    func testSmartDefaultRemapsAfterSwapAndResetPreservesItAcrossReopen() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DraftStore(root: root), gate = CropGate()
        let draft = try await storedDraft(store)
        let session = DraftSession(store: store, analyzer: gate)
        session.open(draft)
        await gate.waitForRequest()
        let first = draft.assets[0].id, second = draft.assets[1].id
        session.swap(first, second)
        await session.chooseLayout(ratio: .story, draftID: draft.id)
        await gate.release(CropSubject.vision(face))
        await session.finishAnalysis()
        let automatic = try XCTUnwrap(session.activeDraft?.crop(for: first))
        XCTAssertFalse(automatic.manual)
        XCTAssertFalse(automatic.analysisPending)
        XCTAssertEqual(automatic.zoom, 1)
        let current = try XCTUnwrap(session.activeDraft)
        let cell = try XCTUnwrap(current.renderComposition?.cells.first { $0.asset.id == first })
        let frame = current.resolvedStyle.rect(cell.frame, in: CGSize(width: 1000, height: 1000 / current.ratio.aspect)).size
        let visible = try XCTUnwrap(automatic.visibleRect(source: CGSize(width: 400, height: 300), frame: frame))
        XCTAssertLessThanOrEqual(visible.minX / 400, 0.70 + 1e-9)
        XCTAssertGreaterThanOrEqual(visible.maxX / 400, 0.90 - 1e-9)
        session.setCrop(PhotoCrop(x: 0.3, y: 0.7, zoom: 2), assetID: first)
        session.resetCrop(assetID: first)
        XCTAssertEqual(session.activeDraft?.crop(for: first), automatic)
        await session.flushEdits()
        session.closeDraft()
        let saved = try await store.loadAll().first
        XCTAssertEqual(saved?.crop(for: first), automatic)
        session.open(try XCTUnwrap(saved))
        await session.finishAnalysis()
        XCTAssertEqual(session.activeDraft?.crop(for: first), automatic)
        session.closeDraft()
    }

    func testFailureAndEmptyEvidenceKeepCenteredEditableExportInput() async throws {
        for fails in [false, true] {
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let store = DraftStore(root: root)
            let draft = try await storedDraft(store)
            let session = DraftSession(store: store, analyzer: EmptyCropAnalyzer(fails: fails))
            session.open(draft)
            await session.finishAnalysis()
            for asset in draft.assets {
                let crop = try XCTUnwrap(session.activeDraft?.crop(for: asset.id))
                XCTAssertEqual(crop.x, 0.5); XCTAssertEqual(crop.y, 0.5)
                XCTAssertFalse(crop.analysisPending)
            }
            XCTAssertNil(session.errorMessage)
            XCTAssertEqual(session.activeDraft?.renderComposition?.cells.count, 3)
            session.setCrop(PhotoCrop(zoom: 2), assetID: draft.assets[0].id)
            await session.flushEdits()
            XCTAssertEqual(session.activeDraft?.crop(for: draft.assets[0].id).zoom, 2)
            XCTAssertTrue(session.activeDraft?.crop(for: draft.assets[0].id).manual == true)
            session.closeDraft()
        }
    }

    func testLegacyExplicitCropIsIneligibleAndNewMissingCropIsEligible() throws {
        let old = try JSONDecoder().decode(PhotoCrop.self, from: Data(#"{"x":0.7,"y":0.6,"zoom":2,"manual":false}"#.utf8))
        XCTAssertFalse(old.analysisPending)
        XCTAssertEqual(old.x, 0.7)
        XCTAssertTrue(PhotoCrop().analysisPending)
    }
}

private struct EmptyCropAnalyzer: CropAnalyzing {
    let fails: Bool
    func subject(at url: URL) async throws -> CropSubject? {
        if fails { throw ImportFailure.invalidImage }
        return nil
    }
}
