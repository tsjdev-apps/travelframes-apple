import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PhotoAsset: Codable, Hashable, Sendable {
    let id: UUID
    let original: String
    let pixelWidth: Int
    let pixelHeight: Int
    let orientation: Int
    var displayedWidth: Int { (5...8).contains(orientation) ? pixelHeight : pixelWidth }
    var displayedHeight: Int { (5...8).contains(orientation) ? pixelWidth : pixelHeight }
}

enum ImportSource: String, Codable, Sendable, Identifiable {
    case photos, files
    var id: Self { self }
}
enum ImportFailure: String, Codable, Error, Sendable {
    case unavailable, invalidImage, storage, interrupted
}

struct ImportItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var displayName: String
    let source: ImportSource
    var asset: PhotoAsset?
    var failure: ImportFailure?
}

struct CollageDraft: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var schemaVersion = 1
    var updatedAt = Date()
    var items: [ImportItem] = []
    var canvasRatio: CanvasRatio? = nil
    var layout: LayoutSelection? = nil
    var ratio: CanvasRatio { canvasRatio ?? .portrait }
    var composition: LayoutSuggestion? { CollageLayout.resolved(assets: assets, ratio: ratio, selection: layout) }
    mutating func reconcileLayout() { layout = composition?.selection }
    var assets: [PhotoAsset] { items.compactMap(\.asset) }
    var remainingCapacity: Int { max(0, 6 - items.count) }
}

/// A serial disk boundary. Never awaits a provider while mutating a draft.
actor DraftStore {
    let root: URL
    private let fileManager = FileManager.default
    private let beforeManifest: @Sendable () throws -> Void

    init(root: URL, beforeManifest: @escaping @Sendable () throws -> Void = {}) {
        self.root = root
        self.beforeManifest = beforeManifest
    }

    static var applicationRoot: URL {
        URL.applicationSupportDirectory.appending(path: "TravelFrames/Drafts", directoryHint: .isDirectory)
    }

    nonisolated func directory(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    nonisolated func originalURL(_ asset: PhotoAsset, draftID: UUID) -> URL {
        directory(draftID).appending(path: asset.original)
    }
    nonisolated func thumbnailURL(_ itemID: UUID, draftID: UUID) -> URL {
        directory(draftID).appending(path: "thumbnails/\(itemID.uuidString).jpg")
    }

    private func read(_ id: UUID) throws -> CollageDraft {
        let draft = try JSONDecoder().decode(CollageDraft.self, from: Data(contentsOf: directory(id).appending(path: "draft.json")))
        guard draft.id == id, draft.schemaVersion == 1,
              draft.items.count <= 6,
              Set(draft.items.map(\.id)).count == draft.items.count,
              draft.items.allSatisfy({ item in
                  guard let asset = item.asset else { return true }
                  return asset.id == item.id && asset.original == "originals/\(asset.id.uuidString)"
              }) else { throw ImportFailure.storage }
        return draft
    }

    private func write(_ draft: CollageDraft) throws {
        try JSONEncoder().encode(draft).write(to: directory(draft.id).appending(path: "draft.json"), options: .atomic)
    }

    func create(_ id: UUID) throws -> CollageDraft {
        let folder = directory(id)
        guard !fileManager.fileExists(atPath: folder.path) else { throw ImportFailure.storage }
        try fileManager.createDirectory(at: folder.appending(path: "originals"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: folder.appending(path: "thumbnails"), withIntermediateDirectories: true)
        let draft = CollageDraft(id: id)
        do { try write(draft) } catch { try? fileManager.removeItem(at: folder); throw error }
        return draft
    }

    func loadAll() throws -> [CollageDraft] {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        var drafts: [CollageDraft] = []
        for folder in try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
            // Unsupported manifests are retained untouched for a future reader.
            guard var draft = try? read(id) else { continue }
            let referenced = Set(draft.assets.map { URL(fileURLWithPath: $0.original).lastPathComponent })
            for file in (try? fileManager.contentsOfDirectory(at: folder.appending(path: "originals"), includingPropertiesForKeys: nil)) ?? [] {
                if !referenced.contains(file.lastPathComponent) { try? fileManager.removeItem(at: file) }
            }
            let thumbnailNames = Set(draft.assets.map { "\($0.id.uuidString).jpg" })
            for file in (try? fileManager.contentsOfDirectory(at: folder.appending(path: "thumbnails"), includingPropertiesForKeys: nil)) ?? [] {
                if !thumbnailNames.contains(file.lastPathComponent) { try? fileManager.removeItem(at: file) }
            }
            for index in draft.items.indices {
                if let asset = draft.items[index].asset {
                    if !fileManager.fileExists(atPath: originalURL(asset, draftID: id).path) {
                        draft.items[index].asset = nil
                        draft.items[index].failure = .interrupted
                    } else if !fileManager.fileExists(atPath: thumbnailURL(asset.id, draftID: id).path) {
                        try? makeThumbnail(originalURL(asset, draftID: id), destination: thumbnailURL(asset.id, draftID: id))
                    }
                } else if draft.items[index].failure == nil {
                    draft.items[index].failure = .interrupted
                }
            }
            draft.reconcileLayout()
            try write(draft)
            drafts.append(draft)
        }
        return drafts.sorted { $0.updatedAt > $1.updatedAt }
    }

    func enqueue(_ inputs: [(String, ImportSource)], draftID: UUID, retryID: UUID? = nil) throws -> CollageDraft {
        var draft = try read(draftID)
        if let retryID {
            guard inputs.count == 1, let index = draft.items.firstIndex(where: { $0.id == retryID && $0.asset == nil }) else { throw ImportFailure.storage }
            draft.items[index].displayName = inputs[0].0
            draft.items[index].failure = nil
        } else {
            guard inputs.count <= draft.remainingCapacity else { throw ImportFailure.storage }
            draft.items += inputs.map { ImportItem(id: UUID(), displayName: $0.0, source: $0.1) }
        }
        draft.updatedAt = Date()
        try write(draft)
        return draft
    }

    func fail(_ itemID: UUID, draftID: UUID, failure: ImportFailure) throws -> CollageDraft {
        var draft = try read(draftID)
        guard let index = draft.items.firstIndex(where: { $0.id == itemID && $0.asset == nil }) else { return draft }
        draft.items[index].failure = failure
        try write(draft)
        return draft
    }

    func importFile(_ url: URL, itemID: UUID, draftID: UUID) throws -> CollageDraft {
        var draft = try read(draftID) // A deleted draft cannot be recreated by a late callback.
        guard let index = draft.items.firstIndex(where: { $0.id == itemID && $0.asset == nil }) else { return draft }
        let original = "originals/\(itemID.uuidString)"
        let final = directory(draftID).appending(path: original)
        let staging = directory(draftID).appending(path: "originals/\(UUID().uuidString).staging")
        let thumbnail = thumbnailURL(itemID, draftID: draftID)
        defer { try? fileManager.removeItem(at: staging) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            var coordinationError: NSError?
            var copyError: (any Error)?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readable in
                do {
                    let values = try readable.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ImportFailure.invalidImage }
                    try fileManager.copyItem(at: readable, to: staging)
                } catch { copyError = error }
            }
            if let error = coordinationError ?? copyError {
                if let failure = error as? ImportFailure { throw failure }
                let cocoa = error as NSError
                throw cocoa.domain == NSCocoaErrorDomain && (cocoa.code == NSFileWriteOutOfSpaceError || cocoa.code == NSFileWriteNoPermissionError) ? ImportFailure.storage : ImportFailure.unavailable
            }
            let metadata = try inspect(staging)
            try makeThumbnail(staging, destination: thumbnail)
            do { try fileManager.moveItem(at: staging, to: final) } catch { throw ImportFailure.storage }
            try beforeManifest()
            draft.items[index].asset = PhotoAsset(id: itemID, original: original, pixelWidth: metadata.0, pixelHeight: metadata.1, orientation: metadata.2)
            draft.items[index].failure = nil
            draft.updatedAt = Date()
            draft.reconcileLayout()
            do { try write(draft) } catch { throw ImportFailure.storage }
            return draft
        } catch {
            try? fileManager.removeItem(at: final)
            try? fileManager.removeItem(at: thumbnail)
            throw error
        }
    }

    func previewData(_ asset: PhotoAsset, draftID: UUID, maxPixels: Int = 480) -> Data? {
        if maxPixels > 480, let data = try? thumbnailData(originalURL(asset, draftID: draftID), maxPixels: maxPixels) {
            return data
        }
        let url = thumbnailURL(asset.id, draftID: draftID)
        if !fileManager.fileExists(atPath: url.path) {
            try? makeThumbnail(originalURL(asset, draftID: draftID), destination: url)
        }
        return try? Data(contentsOf: url)
    }

    private func inspect(_ url: URL) throws -> (Int, Int, Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.jpeg.identifier, UTType.heic.identifier, UTType.png.identifier].contains(type),
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { throw ImportFailure.invalidImage }
        return (width, height, properties[kCGImagePropertyOrientation] as? Int ?? 1)
    }

    private func makeThumbnail(_ url: URL, destination: URL) throws {
        try thumbnailData(url, maxPixels: 480).write(to: destination, options: .atomic)
    }

    private func thumbnailData(_ url: URL, maxPixels: Int) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary), CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { throw ImportFailure.invalidImage }
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw ImportFailure.storage }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw ImportFailure.storage }
        return data as Data
    }

    func removeItem(_ itemID: UUID, draftID: UUID) throws -> CollageDraft {
        var draft = try read(draftID)
        let removed = draft.items.first { $0.id == itemID }
        draft.items.removeAll { $0.id == itemID }
        draft.updatedAt = Date()
        draft.reconcileLayout()
        try write(draft) // Commit references before deleting bytes.
        if let asset = removed?.asset { try? fileManager.removeItem(at: originalURL(asset, draftID: draftID)) }
        try? fileManager.removeItem(at: thumbnailURL(itemID, draftID: draftID))
        return draft
    }

    func setLayout(draftID: UUID, templateID: String? = nil, ratio: CanvasRatio? = nil) throws -> CollageDraft {
        var draft = try read(draftID)
        if let ratio { draft.canvasRatio = ratio }
        if let templateID {
            guard let suggestion = CollageLayout.suggestions(assets: draft.assets, ratio: draft.ratio)
                .first(where: { $0.id == templateID }) else { throw ImportFailure.storage }
            draft.layout = suggestion.selection
        }
        draft.reconcileLayout()
        draft.updatedAt = Date()
        try write(draft)
        return draft
    }

    func delete(_ id: UUID) throws { try fileManager.removeItem(at: directory(id)) }
}
