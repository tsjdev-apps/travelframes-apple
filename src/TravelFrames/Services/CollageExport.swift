import Foundation
import ImageIO
import Photos
import Observation
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Sendable {
    case jpeg, png
    var type: UTType { self == .jpeg ? .jpeg : .png }
    var title: String { self == .jpeg ? "JPEG" : "PNG" }
}

extension CanvasRatio {
    var exportSize: CGSize {
        CGSize(width: 1080, height: self == .square ? 1080 : self == .portrait ? 1350 : 1920)
    }
}

enum ExportFailure: Error, Equatable {
    case missingOriginal, rendering, writing, denied, restricted
    var message: String {
        switch self {
        case .missingOriginal: String(localized: "An original photo is unavailable. Replace the affected photo in Photos and try again.")
        case .rendering: String(localized: "The collage could not be rendered. Try a smaller crop zoom or replace a damaged photo, then retry.")
        case .writing: String(localized: "Photos could not confirm the save. Check available storage before trying again. Your draft is unchanged.")
        case .denied: String(localized: "Allow adding photos in Settings to save this collage. Your draft is still editable.")
        case .restricted: String(localized: "Saving to Photos is restricted on this device. Your draft is still editable. Try again when access is available.")
        }
    }
}

/// Private links/copies pin original bytes independently of draft replacement/deletion.
struct ExportSources: Sendable {
    let composition: RenderComposition
    let directory: URL
    func url(for asset: PhotoAsset) -> URL { directory.appending(path: asset.id.uuidString) }
    func remove() { try? FileManager.default.removeItem(at: directory) }
}

extension DraftStore {
    func exportSources(_ composition: RenderComposition) throws -> ExportSources {
        let sources = ExportSources(composition: composition,
            directory: URL.temporaryDirectory.appending(path: "TravelFramesExport-\(UUID().uuidString)"))
        do {
            try FileManager.default.createDirectory(at: sources.directory, withIntermediateDirectories: true)
            for cell in composition.cells {
                guard cell.asset.original == "originals/\(cell.asset.id.uuidString)" else { throw ExportFailure.missingOriginal }
                let original = originalURL(cell.asset, draftID: composition.draftID)
                do { try FileManager.default.linkItem(at: original, to: sources.url(for: cell.asset)) }
                catch { try FileManager.default.copyItem(at: original, to: sources.url(for: cell.asset)) }
            }
            return sources
        } catch {
            sources.remove()
            throw ExportFailure.missingOriginal
        }
    }
}

/// Pixel-only, opaque sRGB raster. No UIKit/display scale, source metadata or editor chrome.
enum CollageRenderer {
    static let jpegQuality = 0.9

    static func encode(_ sources: ExportSources, format: ExportFormat) throws -> Data {
        let composition = sources.composition
        let size = composition.ratio.exportSize
        guard !composition.cells.isEmpty,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ExportFailure.rendering }
        let rgb = composition.style.background.rgb
        context.setFillColor(CGColor(colorSpace: colorSpace, components: [rgb.0, rgb.1, rgb.2, 1])!)
        context.fill(CGRect(origin: .zero, size: size))
        context.interpolationQuality = .high
        // Geometry uses top-left coordinates. Flip each image locally to retain upright pixels.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        for cell in composition.cells {
            try autoreleasepool {
                let rect = composition.style.rect(cell.frame, in: size)
                let sourceSize = CGSize(width: cell.asset.displayedWidth, height: cell.asset.displayedHeight)
                guard let crop = cell.crop.visibleRect(source: sourceSize, frame: rect.size) else { throw ExportFailure.rendering }
                let scale = rect.width / crop.width
                let targetEdge = ceil(max(sourceSize.width, sourceSize.height) * min(1, scale))
                let decodeScale = min(1, targetEdge / max(sourceSize.width, sourceSize.height))
                // Fail explicitly rather than silently undersampling or allocating unbounded panoramas.
                guard sourceSize.width * sourceSize.height * decodeScale * decodeScale <= 32_000_000,
                      let source = CGImageSourceCreateWithURL(sources.url(for: cell.asset) as CFURL,
                        [kCGImageSourceShouldCache: false] as CFDictionary),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(1, Int(targetEdge)),
                        kCGImageSourceShouldCacheImmediately: true
                      ] as CFDictionary),
                      CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { throw ExportFailure.rendering }
                context.saveGState()
                defer { context.restoreGState() }
                let radius = composition.style.cornerRadius(in: rect, canvas: size)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.clip()
                let draw = CGRect(x: rect.minX - crop.minX * scale, y: rect.minY - crop.minY * scale,
                                  width: sourceSize.width * scale, height: sourceSize.height * scale)
                context.translateBy(x: draw.minX, y: draw.maxY)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(origin: .zero, size: draw.size))
            }
        }
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else { throw ExportFailure.rendering }
        // New raster: intentionally never copy EXIF, GPS or source properties.
        CGImageDestinationAddImage(destination, image,
            format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary : nil)
        guard CGImageDestinationFinalize(destination) else { throw ExportFailure.rendering }
        return data as Data
    }
}

enum PhotosAccess: Sendable { case notDetermined, allowed, denied, restricted }

protocol PhotosWriting: Sendable {
    func authorization() async -> PhotosAccess
    func requestAuthorization() async -> PhotosAccess
    func write(_ data: Data, format: ExportFormat) async throws
}

struct SystemPhotosWriter: PhotosWriting {
    private func access(_ status: PHAuthorizationStatus) -> PhotosAccess {
        switch status {
        case .notDetermined: .notDetermined
        case .authorized, .limited: .allowed
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .restricted
        }
    }
    func authorization() async -> PhotosAccess { access(PHPhotoLibrary.authorizationStatus(for: .addOnly)) }
    func requestAuthorization() async -> PhotosAccess { access(await PHPhotoLibrary.requestAuthorization(for: .addOnly)) }
    func write(_ data: Data, format: ExportFormat) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.uniformTypeIdentifier = format.type.identifier
            options.originalFilename = "TravelFrames.\(format == .jpeg ? "jpg" : "png")"
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: options)
        }
    }
}

@MainActor @Observable
final class ExportController {
    enum State: Equatable {
        case ready, authorizing, rendering, writing, saved, failed(ExportFailure)
        var busy: Bool { self == .authorizing || self == .rendering || self == .writing }
    }
    private(set) var state: State = .ready
    private(set) var lastFormat: ExportFormat = .jpeg
    private let writer: any PhotosWriting
    init(writer: any PhotosWriting = SystemPhotosWriter()) { self.writer = writer }

    func resetFeedback() { if !state.busy { state = .ready } }

    /// Claim single-flight synchronously, before the first suspension or rapid second tap.
    @discardableResult
    func save(_ composition: RenderComposition, store: DraftStore, format: ExportFormat) -> Task<Void, Never>? {
        guard !state.busy else { return nil }
        state = .authorizing
        lastFormat = format
        return Task {
            do {
                let sources = try await store.exportSources(composition)
                defer { sources.remove() }
                var access = await writer.authorization()
                if access == .notDetermined { access = await writer.requestAuthorization() }
                guard access == .allowed else { throw access == .denied ? ExportFailure.denied : ExportFailure.restricted }
                state = .rendering
                let data = try await Task.detached(priority: .userInitiated) { try CollageRenderer.encode(sources, format: format) }.value
                state = .writing
                do { try await writer.write(data, format: format) }
                catch { throw ExportFailure.writing }
                state = .saved
            } catch { state = .failed((error as? ExportFailure) ?? .rendering) }
        }
    }
}

#if DEBUG
/// Isolated automation/preview boundary; no personal library or authorization history.
actor FixturePhotosWriter: PhotosWriting {
    enum Outcome: String { case saved, denied, restricted, failed, progress }
    let outcome: Outcome
    init(_ outcome: Outcome) { self.outcome = outcome }
    func authorization() -> PhotosAccess { outcome == .denied ? .denied : outcome == .restricted ? .restricted : .allowed }
    func requestAuthorization() -> PhotosAccess { authorization() }
    func write(_ data: Data, format: ExportFormat) async throws {
        if outcome == .progress { try await Task.sleep(for: .seconds(3)) }
        if outcome == .failed { throw ExportFailure.writing }
    }
}
#endif
