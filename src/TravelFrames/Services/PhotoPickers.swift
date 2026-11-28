import SwiftUI
@preconcurrency import PhotosUI
import UniformTypeIdentifiers

struct ImportRepresentation: Sendable {
    let url: URL
    var temporary = false
}

struct ImportSelection: Sendable {
    let displayName: String
    let source: ImportSource
    let load: @Sendable () async throws -> ImportRepresentation

    static func photo(_ provider: NSItemProvider, fallback: String) -> Self {
        let box = PhotoProvider(provider)
        return Self(displayName: provider.suggestedName ?? fallback, source: .photos) { try await box.load() }
    }

    static func file(_ url: URL) -> Self {
        Self(displayName: url.lastPathComponent, source: .files) { ImportRepresentation(url: url) }
    }
}

/// NSItemProvider's callback owns the representation lifetime. Copy before returning.
private final class PhotoProvider: @unchecked Sendable {
    let provider: NSItemProvider
    init(_ provider: NSItemProvider) { self.provider = provider }
    func load() async throws -> ImportRepresentation {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
                guard let url, error == nil else { continuation.resume(throwing: ImportFailure.unavailable); return }
                let copy = URL.temporaryDirectory.appending(path: UUID().uuidString)
                do {
                    try FileManager.default.copyItem(at: url, to: copy)
                    continuation.resume(returning: ImportRepresentation(url: copy, temporary: true))
                } catch {
                    try? FileManager.default.removeItem(at: copy)
                    continuation.resume(throwing: ImportFailure.storage)
                }
            }
        }
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    let limit: Int
    let finished: ([ImportSelection]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = max(1, limit)
        configuration.selection = .ordered
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let finished: ([ImportSelection]) -> Void
        init(finished: @escaping ([ImportSelection]) -> Void) { self.finished = finished }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            finished(results.enumerated().map { index, result in
                ImportSelection.photo(result.itemProvider, fallback: String(localized: "Photo \(index + 1)"))
            })
        }
    }
}

struct FilesPicker: UIViewControllerRepresentable {
    let finished: ([ImportSelection]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let finished: ([ImportSelection]) -> Void
        init(finished: @escaping ([ImportSelection]) -> Void) { self.finished = finished }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            // Files does not promise selection order; assign one stable order for this batch.
            finished(urls.sorted { $0.absoluteString < $1.absoluteString }.map(ImportSelection.file))
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finished([]) }
    }
}

#if DEBUG
/// Explicit UI-test picker boundary. Results still use the production copy/manifest path.
struct DeterministicPicker: View {
    let source: ImportSource
    let retrying: Bool
    var fixtureIndex = 0
    let finished: ([ImportSelection]) -> Void
    var body: some View {
        VStack(spacing: 24) {
            Button("Cancel") { finished([]) }.accessibilityIdentifier("testPicker.cancel")
            Button("Choose test photos") {
                let good = Self.image(index: fixtureIndex)
                let success = ImportSelection(displayName: "IMG_0001.JPG", source: source) { ImportRepresentation(url: good, temporary: true) }
                let failure = ImportSelection(displayName: "Langer deutscher Dateiname einer fehlgeschlagenen Reiseaufnahme.png", source: source) { throw ImportFailure.unavailable }
                finished(retrying || source == .photos ? [success] : [success, failure])
            }.accessibilityIdentifier("testPicker.choose")
        }.buttonStyle(.bordered)
    }
    private static func image(index: Int) -> URL {
        let url = URL.temporaryDirectory.appending(path: "uitest-\(UUID().uuidString).jpg")
        let sizes = [CGSize(width: 320, height: 160), CGSize(width: 160, height: 240), CGSize(width: 200, height: 200)]
        let size = sizes[index % sizes.count]
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: size.height * 0.2, width: size.width, height: 5))
            UIColor.white.setFill()
            for mark in 0...index {
                context.fill(CGRect(x: 8 + Double(mark) * 12, y: 8, width: 5, height: 20))
            }
            context.fill(CGRect(x: size.width - 16, y: size.height * 0.2 - 8, width: 8, height: 20))
        }
        try? image.jpegData(compressionQuality: 0.9)?.write(to: url)
        return url
    }
}
#endif
