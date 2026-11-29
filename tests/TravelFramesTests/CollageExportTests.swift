import XCTest
import UIKit
import ImageIO
@testable import TravelFrames

@MainActor final class CollageExportTests: XCTestCase {
    private var root: URL!
    private var store: DraftStore!
    override func setUp() async throws {
        root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        store = DraftStore(root: root.appending(path: "drafts"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    /// Top-left yellow corner, green stripe and off-center blue landmark expose orientation/crop errors.
    private func fixture(_ name: String = "source.png", orientation: Int = 1, type: String = "public.png", color: UIColor = .red) throws -> URL {
        let url = root.appending(path: name)
        let context = try XCTUnwrap(CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.translateBy(x: 0, y: 400); context.scaleBy(x: 1, y: -1)
        context.setFillColor(color.cgColor); context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        context.setFillColor(UIColor.yellow.cgColor); context.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        context.setFillColor(UIColor.green.cgColor); context.fill(CGRect(x: 120, y: 0, width: 40, height: 400))
        context.setFillColor(UIColor.blue.cgColor); context.fill(CGRect(x: 420, y: 200, width: 40, height: 40))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), [kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 52.5],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "private fixture comment"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
    private func imported(_ url: URL, count: Int = 1) async throws -> CollageDraft {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        for _ in 0..<count { await session.importSelections([.file(url)], draftID: id) }
        return try XCTUnwrap(session.activeDraft)
    }
    private func image(_ draft: CollageDraft, format: ExportFormat = .png) async throws -> CGImage {
        let sources = try await store.exportSources(XCTUnwrap(draft.renderComposition))
        defer { sources.remove() }
        let data = try CollageRenderer.encode(sources, format: format)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, format.type.identifier)
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNil(exif?[kCGImagePropertyExifUserComment])
        XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal])
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
    private func sample(_ image: CGImage, _ x: Int, _ y: Int, _ color: UIColor, tolerance: Double = 0.05, file: StaticString = #filePath, line: UInt = #line) throws {
        let region = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(region, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        for (actual, expected) in zip(pixel.prefix(3), [r, g, b]) {
            XCTAssertEqual(Double(actual) / 255, expected, accuracy: tolerance, "Pixel (\(x), \(y))", file: file, line: line)
        }
    }

    func testRealVisionPortraitOrientationAndExportContainment() async throws {
        let resource = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "astronaut", withExtension: "png"))
        let portrait = try XCTUnwrap(UIImage(contentsOfFile: resource.path))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        // A real face at the left of a wide source: the centered square clips it.
        let visible = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 512), format: format).image { context in
            UIColor.gray.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1024, height: 512))
            portrait.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512))
        }
        var observations: [CropSubject] = []
        for orientation in [1, 6, 2] {
            let encoded: UIImage
            if orientation == 6 {
                let rotated = UIImage(cgImage: try XCTUnwrap(visible.cgImage), scale: 1, orientation: .left)
                encoded = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 1024), format: format).image { _ in rotated.draw(in: CGRect(x: 0, y: 0, width: 512, height: 1024)) }
            } else if orientation == 2 {
                let mirrored = UIImage(cgImage: try XCTUnwrap(visible.cgImage), scale: 1, orientation: .upMirrored)
                encoded = UIGraphicsImageRenderer(size: visible.size, format: format).image { _ in mirrored.draw(in: CGRect(origin: .zero, size: visible.size)) }
            } else { encoded = visible }
            let url = root.appending(path: "portrait-\(orientation).png")
            let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(writer, try XCTUnwrap(encoded.cgImage), [kCGImagePropertyOrientation: orientation] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(writer))
            let detected = try await VisionCropAnalyzer.shared.subject(at: url)
            let subject = try XCTUnwrap(detected)
            observations.append(subject)
            XCTAssertLessThan(subject.bounds.midX, 0.35)
            XCTAssertLessThan(subject.bounds.midY, 0.5)
            var draft = try await imported(url)
            draft.canvasRatio = .square
            let asset = try XCTUnwrap(draft.assets.first)
            let crop = subject.crop(source: CGSize(width: asset.displayedWidth, height: asset.displayedHeight), frame: CGSize(width: 1080, height: 1080))
            let rect = try XCTUnwrap(crop.visibleRect(source: CGSize(width: 1024, height: 512), frame: CGSize(width: 1080, height: 1080)))
            XCTAssertLessThan(subject.bounds.minX * 1024, 256, "Centered crop must clip the face")
            XCTAssertLessThanOrEqual(rect.minX / 1024, subject.bounds.minX + 0.001)
            XCTAssertGreaterThanOrEqual(rect.maxX / 1024, subject.bounds.maxX - 0.001)
            draft.crops = [asset.id: crop]
            let output = try await image(draft)
            // Both representations produce an encoded square from the same document crop.
            XCTAssertEqual(output.width, 1080)
            XCTAssertEqual(output.height, 1080)
        }
        XCTAssertEqual(observations[0].bounds.midY, observations[1].bounds.midY, accuracy: 0.03)
        XCTAssertEqual(observations[0].bounds.midX, observations[2].bounds.midX, accuracy: 0.03)
    }

    func testRealVisionSubjectlessLandscapeKeepsCenteredUsableCrop() async throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 300), format: format).pngData { context in
            UIColor.gray.setFill(); context.fill(CGRect(x: 0, y: 0, width: 600, height: 300))
        }
        let url = root.appending(path: "subjectless-landscape.png")
        try data.write(to: url)
        let initial = try await imported(url)
        let session = DraftSession(store: store)
        session.open(initial)
        await session.finishAnalysis()
        await session.flushEdits()
        var draft = try XCTUnwrap(session.activeDraft)
        let id = try XCTUnwrap(draft.assets.first?.id)
        XCTAssertEqual(draft.crop(for: id).x, 0.5)
        XCTAssertEqual(draft.crop(for: id).y, 0.5)
        XCTAssertFalse(draft.crop(for: id).analysisPending)
        XCTAssertNil(session.errorMessage)
        draft.canvasRatio = .square
        let output = try await image(draft)
        try sample(output, 540, 540, .gray)
        session.setCrop(PhotoCrop(zoom: 2), assetID: id)
        XCTAssertEqual(session.activeDraft?.crop(for: id).zoom, 2)
        await session.flushEdits()
        session.closeDraft()
    }

    func testControlledSmartSubjectReachesExportAtUpperRight() async throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format).pngData { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            UIColor.red.setFill(); context.fill(CGRect(x: 280, y: 36, width: 80, height: 72))
            UIColor.blue.setFill(); context.fill(CGRect(x: 356, y: 36, width: 4, height: 72))
        }
        let url = root.appending(path: "controlled-subject.png")
        try data.write(to: url)
        var draft = try await imported(url)
        draft.canvasRatio = .square
        let subject = try XCTUnwrap(CropSubject.vision(CGRect(x: 0.70, y: 0.64, width: 0.20, height: 0.24)))
        let asset = try XCTUnwrap(draft.assets.first)
        draft.crops = [asset.id: subject.crop(source: CGSize(width: 400, height: 300), frame: CGSize(width: 1080, height: 1080))]
        let output = try await image(draft)
        // Independent expectation: source x=356.7,y=55.6 maps to output (1068,200).
        // The centered crop would show red here and entirely clip this blue edge.
        try sample(output, 1068, 200, .blue)
        try sample(output, 900, 200, .red)
        try sample(output, 900, 800, .white)
    }

    func testCustomBackgroundPersistsAndExportsInBothFormats() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([.file(try fixture())], draftID: id)
        let color = try XCTUnwrap(CanvasBackground(hex: "#2F6BFF"))
        session.edit { $0.style = CollageStyle(margin: 60, background: color) }
        await session.flushEdits()
        session.closeDraft()
        await session.refresh()
        let draft = try XCTUnwrap(session.recentDrafts.first)
        XCTAssertEqual(draft.resolvedStyle.background, color)
        for format in ExportFormat.allCases {
            let output = try await image(draft, format: format)
            try sample(output, 10, 10, UIColor(red: 47.0 / 255, green: 107.0 / 255, blue: 1, alpha: 1))
            XCTAssertTrue([CGImageAlphaInfo.none, .noneSkipLast, .noneSkipFirst].contains(output.alphaInfo))
        }
    }

    func testEncodingsSizesAndOpaqueBackgroundForEveryRatio() async throws {
        var draft = try await imported(fixture())
        draft.style = CollageStyle(margin: 30, background: .ocean)
        for (ratio, height) in [(CanvasRatio.square, 1080), (.portrait, 1350), (.story, 1920)] {
            draft.canvasRatio = ratio
            for format in ExportFormat.allCases {
                let output = try await image(draft, format: format)
                XCTAssertEqual(output.width, 1080); XCTAssertEqual(output.height, height)
                try sample(output, 10, 10, UIColor(red: 0.12, green: 0.42, blue: 0.55, alpha: 1))
                try sample(output, 540, height / 2, .red)
                XCTAssertTrue([CGImageAlphaInfo.none, .noneSkipLast, .noneSkipFirst].contains(output.alphaInfo))
            }
        }
    }

    func testWorkedGeometryOrderingGapsCornersAndIsolatedCrop() async throws {
        let first = try fixture("lead.png")
        let second = try fixture("left.png", color: .green)
        let third = try fixture("right.png", color: .blue)
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        for url in [first, second, third] { await session.importSelections([.file(url)], draftID: id) }
        var draft = try XCTUnwrap(session.activeDraft)
        draft.layout = LayoutSelection(templateID: "three.top.v1", assetIDs: draft.assets.map(\.id))
        draft.style = CollageStyle(spacing: 12 / 1.08, margin: 30 / 1.08, background: .white)
        // Independent arithmetic: lower columns [30,534), [546,1050), seam x=540.
        for format in ExportFormat.allCases {
            let square = try await image(draft, format: format)
            try sample(square, 500, 400, .red)
            try sample(square, 400, 1100, .green)
            try sample(square, 900, 1100, .blue)
            try sample(square, 540, 1100, .white)
            try sample(square, 520, 1100, .green)
            try sample(square, 560, 1100, .blue)
            try sample(square, 20, 1100, .white)
            try sample(square, 500, 804, .white) // horizontal seam 30+1290*.6=804
            draft.style?.radius = 60 / 1.08
            let rounded = try await image(draft, format: format)
            if format == .png {
                for (name, reference) in [("Reference-1080x1350-square", square), ("Reference-1080x1350-rounded", rounded)] {
                    let attachment = XCTAttachment(image: UIImage(cgImage: reference))
                    attachment.name = name
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
            try sample(rounded, 33, 813, .white)
            try sample(rounded, 400, 1100, .green)
            // Only right crop changes; left/lead remain fixed.
            draft.crops = [draft.assets[2].id: PhotoCrop(x: 0.6, y: 0.6, zoom: 2, manual: true)]
            let changed = try await image(draft, format: format)
            try sample(changed, 400, 1100, .green)
            try sample(changed, 500, 400, .red)
            draft.style?.radius = 0
        }
        let frames = CollageLayout.templates(count: 3)[0].frames
        let style = CollageStyle(spacing: 12 / 1.08, margin: 30 / 1.08)
        XCTAssertEqual(style.rect(frames[1], in: CGSize(width: 1080, height: 1350)).width, 504, accuracy: 0.001)
        let odd = CGSize(width: 1081, height: 1351)
        let a = style.rect(frames[1], in: odd), b = style.rect(frames[2], in: odd)
        XCTAssertEqual(b.minX - a.maxX, 12 * 1081 / 1080, accuracy: 0.0001)
        XCTAssertEqual(a.width, b.width, accuracy: 0.0001)
    }

    func testAsymmetricManualCropAndOrientationExactlyOnce() async throws {
        for orientation in [1, 6] {
            var draft = try await imported(fixture("orientation-\(orientation).jpg", orientation: orientation, type: "public.jpeg"))
            draft.canvasRatio = .square
            let id = try XCTUnwrap(draft.assets.first?.id)
            draft.crops = [id: orientation == 1 ? PhotoCrop(x: 0.7, y: 0.55, zoom: 2) : PhotoCrop(x: 0.45, y: 0.7, zoom: 2)]
            for format in ExportFormat.allCases {
                let output = try await image(draft, format: format)
                try sample(output, orientation == 1 ? 640 : 540, orientation == 1 ? 540 : 640, .blue, tolerance: 0.1)
                try sample(output, 100, 100, .red, tolerance: 0.1)
            }
        }
    }

    func testAllEightOrientationsIncludingMirroring() async throws {
        // Source landmark center is (440,220). These output points are calculated
        // independently using EXIF transforms followed by the centered 400px crop.
        let points = [(918,594), (162,594), (162,486), (918,486),
                      (594,918), (486,918), (486,162), (594,162)]
        for orientation in 1...8 {
            var draft = try await imported(fixture("mirror-\(orientation).jpg", orientation: orientation, type: "public.jpeg"))
            draft.canvasRatio = .square
            let output = try await image(draft)
            let point = points[orientation - 1]
            try sample(output, point.0, point.1, .blue, tolerance: 0.1)
        }
    }

    func testSnapshotUsesLatestUnsavedCropAndSurvivesDeletion() async throws {
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([.file(try fixture())], draftID: id)
        session.edit({ $0.canvasRatio = .square }, completed: false)
        session.setCrop(PhotoCrop(x: 0.7, y: 0.55, zoom: 2), assetID: try XCTUnwrap(session.activeDraft?.assets.first?.id), completed: false)
        let draft = try XCTUnwrap(session.activeDraft)
        let sources = try await store.exportSources(XCTUnwrap(draft.renderComposition))
        defer { sources.remove() }
        // Source links are pinned; closing/deletion cannot invalidate an ongoing export.
        try await store.delete(id)
        let data = try CollageRenderer.encode(sources, format: .png)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let output = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        try sample(output, 640, 540, .blue)
        for size in [CGSize(width: 375, height: 667), CGSize(width: 1194, height: 834)] {
            _ = EditorPresentation.usesInspector(width: size.width, height: size.height, accessibilityText: false)
            session.selectedTool = .style
            XCTAssertEqual(try CollageRenderer.encode(sources, format: .png), data)
        }
    }

    func testAuthorizationSingleFlightFailureCleanupAndRetry() async throws {
        let draft = try await imported(fixture())
        let writer = ControlledPhotosWriter()
        await writer.holdNextWrite()
        let controller = ExportController(writer: writer)
        let composition = try XCTUnwrap(draft.renderComposition)
        let task = try XCTUnwrap(controller.save(composition, store: store, format: .png))
        XCTAssertNil(controller.save(composition, store: store, format: .png))
        await writer.waitUntilWriting()
        XCTAssertEqual(controller.state, .writing)
        XCTAssertNil(controller.save(composition, store: store, format: .jpeg))
        await writer.finishWrite()
        await task.value
        XCTAssertEqual(controller.state, .saved)
        let first = await writer.counts()
        XCTAssertEqual(first.requests, 1); XCTAssertEqual(first.writes, 1)
        let cleaned = await writer.resourcesRemoved()
        XCTAssertTrue(cleaned)
        await writer.configure(.denied)
        await controller.save(composition, store: store, format: .png)?.value
        XCTAssertEqual(controller.state, .failed(.denied))
        let denied = await writer.counts()
        XCTAssertEqual(denied.writes, 1); XCTAssertEqual(denied.requests, 1)
        await writer.configure(.restricted)
        await controller.save(composition, store: store, format: .png)?.value
        XCTAssertEqual(controller.state, .failed(.restricted))
        await writer.configure(.allowed, fails: true)
        await controller.save(composition, store: store, format: .jpeg)?.value
        XCTAssertEqual(controller.state, .failed(.writing))
        let failureCleaned = await writer.resourcesRemoved()
        XCTAssertTrue(failureCleaned)
        await writer.configure(.allowed)
        await controller.save(composition, store: store, format: .jpeg)?.value
        XCTAssertEqual(controller.state, .saved)
        let final = await writer.counts()
        XCTAssertEqual(final.writes, 3)
        // The controller never edits or invalidates the stored draft.
        let reopened = try await store.loadAll()
        XCTAssertEqual(reopened.first?.assets, draft.assets)
    }

    func testFirstUseDenialPrecedesDecodeAndRecoveryRequiresExplicitRetry() async throws {
        let source = try fixture()
        let draft = try await imported(source)
        let original = store.originalURL(try XCTUnwrap(draft.assets.first), draftID: draft.id)
        try Data("corrupt original".utf8).write(to: original, options: .atomic)
        let writer = ControlledPhotosWriter()
        await writer.firstUseResponse(.denied)
        let controller = ExportController(writer: writer)
        let composition = try XCTUnwrap(draft.renderComposition)
        await controller.save(composition, store: store, format: .png)?.value
        XCTAssertEqual(controller.state, .failed(.denied), "Denial must stop before decoding")
        let counts = await writer.counts()
        XCTAssertEqual(counts.requests, 1); XCTAssertEqual(counts.writes, 0)
        let cleaned = await writer.resourcesRemoved()
        XCTAssertTrue(cleaned)
        try Data(contentsOf: source).write(to: original, options: .atomic)
        await writer.configure(.allowed)
        XCTAssertEqual(controller.state, .failed(.denied))
        await controller.save(composition, store: store, format: .png)?.value
        XCTAssertEqual(controller.state, .saved)
        let retried = await writer.counts()
        XCTAssertEqual(retried.requests, 1); XCTAssertEqual(retried.writes, 1)
    }

    func testDecodeFailureAfterAuthorizationAndMissingOriginalDoNotWrite() async throws {
        let draft = try await imported(fixture())
        let asset = try XCTUnwrap(draft.assets.first)
        let url = store.originalURL(asset, draftID: draft.id)
        try Data("damaged".utf8).write(to: url)
        let writer = ControlledPhotosWriter()
        let controller = ExportController(writer: writer)
        let composition = try XCTUnwrap(draft.renderComposition)
        await controller.save(composition, store: store, format: .png)?.value
        XCTAssertEqual(controller.state, .failed(.rendering))
        let counts = await writer.counts()
        XCTAssertEqual(counts.requests, 1); XCTAssertEqual(counts.writes, 0)
        try FileManager.default.removeItem(at: url)
        await controller.save(composition, store: store, format: .png)?.value
        XCTAssertEqual(controller.state, .failed(.missingOriginal))
    }

    func testPhotosOnlyImportEditReopenAndSingleConfirmedSave() async throws {
        let photo = try fixture("photos.png")
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([ImportSelection(displayName: "Photos selection", source: .photos) { ImportRepresentation(url: photo) }], draftID: id)
        let asset = try XCTUnwrap(session.activeDraft?.assets.first)
        session.setCrop(PhotoCrop(x: 0.65, y: 0.6, zoom: 2, manual: true), assetID: asset.id)
        session.edit { $0.style = CollageStyle(spacing: 12, margin: 28, radius: 40, background: .ocean) }
        await session.flushEdits()
        let edited = try XCTUnwrap(session.activeDraft)
        session.closeDraft()
        try FileManager.default.removeItem(at: photo)
        await session.refresh()
        session.open(try XCTUnwrap(session.recentDrafts.first))
        XCTAssertEqual(session.activeDraft?.crop(for: asset.id), edited.crop(for: asset.id))
        XCTAssertEqual(session.activeDraft?.items.first?.source, .photos)
        let beforeSave = session.activeDraft
        for format in ExportFormat.allCases {
            let writer = ControlledPhotosWriter()
            await writer.holdNextWrite()
            let controller = ExportController(writer: writer)
            let snapshot = try XCTUnwrap(session.activeDraft?.renderComposition)
            let save = controller.save(snapshot, store: store, format: format)
            XCTAssertNil(controller.save(snapshot, store: store, format: format))
            await writer.waitUntilWriting()
            XCTAssertNil(controller.save(snapshot, store: store, format: format))
            await writer.finishWrite()
            await save?.value
            XCTAssertEqual(controller.state, .saved)
            let counts = await writer.counts()
            XCTAssertEqual(counts.writes, 1)
            XCTAssertEqual(session.activeDraft, beforeSave)
        }
    }

    func testMixedSourcesEditDisconnectReopenAndSave() async throws {
        let photo = try fixture("photo.heic", orientation: 6, type: "public.heic")
        let file = try fixture("drive.jpg", type: "public.jpeg")
        let session = DraftSession(store: store, analyzer: nil)
        await session.createDraft()
        let id = try XCTUnwrap(session.activeDraft?.id)
        await session.importSelections([ImportSelection(displayName: "Photos HEIC", source: .photos) { ImportRepresentation(url: photo) }, .file(file), .file(file)], draftID: id)
        await session.chooseLayout("three.top.v1", draftID: id)
        session.edit { $0.style = CollageStyle(spacing: 12, margin: 28, radius: 40, background: .ocean) }
        session.setCrop(PhotoCrop(x: 0.7, y: 0.6, zoom: 2), assetID: try XCTUnwrap(session.activeDraft?.assets.last?.id))
        await session.flushEdits()
        session.closeDraft()
        try FileManager.default.removeItem(at: photo); try FileManager.default.removeItem(at: file)
        await session.refresh()
        let reopened = try XCTUnwrap(session.recentDrafts.first)
        session.open(reopened)
        XCTAssertEqual(reopened.assets.count, 3)
        XCTAssertEqual(Set(reopened.items.map(\.source)), [.photos, .files])
        let writer = ControlledPhotosWriter()
        let controller = ExportController(writer: writer)
        await controller.save(try XCTUnwrap(reopened.renderComposition), store: store, format: .jpeg)?.value
        XCTAssertEqual(controller.state, .saved)
        let counts = await writer.counts()
        XCTAssertEqual(counts.writes, 1)
    }
}

private actor ControlledPhotosWriter: PhotosWriting {
    var access: PhotosAccess = .notDetermined
    var fails = false
    var requests = 0
    var writes = 0
    var sourceFolders: [URL] = []
    var requestedAccess: PhotosAccess = .allowed
    var holding = false
    var started: CheckedContinuation<Void, Never>?
    var completion: CheckedContinuation<Void, Never>?
    func holdNextWrite() { holding = true }
    func waitUntilWriting() async {
        if writes > 0 { return }
        await withCheckedContinuation { started = $0 }
    }
    func finishWrite() { holding = false; completion?.resume(); completion = nil }
    func firstUseResponse(_ response: PhotosAccess) { access = .notDetermined; requestedAccess = response }
    private func captureFolders() {
        sourceFolders = ((try? FileManager.default.contentsOfDirectory(at: .temporaryDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("TravelFramesExport-") }
    }
    func configure(_ access: PhotosAccess, fails: Bool = false) { self.access = access; self.fails = fails }
    func authorization() -> PhotosAccess { captureFolders(); return access }
    func requestAuthorization() -> PhotosAccess { requests += 1; access = requestedAccess; return access }
    func write(_ data: Data, format: ExportFormat) async throws {
        writes += 1
        captureFolders()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, format.type.identifier)
        started?.resume(); started = nil
        if holding { await withCheckedContinuation { completion = $0 } }
        if fails { throw ExportFailure.writing }
    }
    func counts() -> (requests: Int, writes: Int) { (requests, writes) }
    func resourcesRemoved() -> Bool { sourceFolders.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) } }
}
