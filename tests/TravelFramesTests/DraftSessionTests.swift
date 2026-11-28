import XCTest
import UIKit
import ImageIO
@testable import TravelFrames

@MainActor
final class DraftSessionTests: XCTestCase {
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
        let session = DraftSession(store: store)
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
        session.setCrop(PhotoCrop(), assetID: ids[0])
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
        let session = DraftSession(store: store)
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
        let failedReplacement = DraftSession(store: failing)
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
        let session = DraftSession(store: store)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        let failing = DraftStore(root: home.appending(path: "drafts"), beforeManifest: { throw ImportFailure.storage })
        let failedSession = DraftSession(store: failing)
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
        let session = DraftSession(store: store)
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
        let session = DraftSession(store: store)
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
        let session = DraftSession(store: store)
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
        await session.importSelections([ImportSelection(displayName: "truncated.png", source: .files) { ImportRepresentation(url: validPNG) }], draftID: id, retryID: partial.items[1].id)
        let retried = try XCTUnwrap(session.activeDraft)
        XCTAssertEqual(retried.items.map(\.id), partial.items.map(\.id))
        XCTAssertEqual(retried.assets.count, 3)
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
        let session = DraftSession(store: store)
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
        let session = DraftSession(store: store)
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
        let session = DraftSession(store: store)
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
        let session = DraftSession(store: failingStore)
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
                        let style = CollageStyle(spacing: 40, margin: 80, radius: 100)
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
        XCTAssertEqual(partial.spacing, 40)
        XCTAssertEqual(partial.margin, 0)
        XCTAssertEqual(partial.background, .ivory)
    }
}
