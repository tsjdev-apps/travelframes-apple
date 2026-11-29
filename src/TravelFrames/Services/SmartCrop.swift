import Foundation
import ImageIO
import Vision
import CoreML

/// A single upright normalized rectangle, with a top-left origin. No identity data.
struct CropSubject: Sendable, Equatable {
    let bounds: CGRect

    static func vision(_ box: CGRect) -> CropSubject? {
        guard [box.minX, box.minY, box.width, box.height].allSatisfy(\.isFinite),
              box.width > 0, box.height > 0,
              box.minX >= 0, box.minY >= 0, box.maxX <= 1, box.maxY <= 1 else { return nil }
        return CropSubject(bounds: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
    }

    /// Largest reliable face, then largest salient region; ties prefer top, then left.
    static func select(faces: [(CGRect, Float)], saliency: [(CGRect, Float)]) -> CropSubject? {
        func best(_ candidates: [(CGRect, Float)]) -> CropSubject? {
            candidates.filter { $0.1 >= 0.5 }.compactMap { vision($0.0) }.sorted {
                let a = $0.bounds, b = $1.bounds
                if a.width * a.height != b.width * b.height { return a.width * a.height > b.width * b.height }
                if a.minY != b.minY { return a.minY < b.minY }
                return a.minX < b.minX
            }.first
        }
        return best(faces) ?? best(saliency)
    }

    func crop(source: CGSize, frame: CGSize) -> PhotoCrop {
        guard let base = CollageLayout.crop(source: source, frame: frame) else { return PhotoCrop() }
        func center(_ low: Double, _ high: Double, _ extent: Double) -> Double {
            // Nearest position to centered that contains the full interval. If it
            // cannot fit, center the subject; image-edge clamping breaks ties.
            guard high - low <= extent else { return (low + high) / 2 }
            let lower = high - extent / 2, upper = low + extent / 2
            return min(upper, max(lower, 0.5))
        }
        return PhotoCrop(x: center(bounds.minX, bounds.maxX, base.width / source.width),
                         y: center(bounds.minY, bounds.maxY, base.height / source.height))
            .clamped(source: source, frame: frame)
    }
}

protocol CropAnalyzing: Sendable {
    func subject(at url: URL) async throws -> CropSubject?
}

/// One serial executor shared by sessions bounds decoding and Vision work to one
/// image. Synchronous requests run on this actor, never on the UI actor.
actor VisionCropAnalyzer: CropAnalyzing {
    static let shared = VisionCropAnalyzer()

    private func configureSimulator(_ request: VNRequest) throws {
        #if targetEnvironment(simulator)
        // Simulator GPU/ANE inference is not available on every host/runtime.
        for (stage, devices) in try request.supportedComputeStageDevices {
            if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                request.setComputeDevice(cpu, for: stage)
            }
        }
        #endif
    }

    func subject(at url: URL) async throws -> CropSubject? {
        try Task.checkCancellation()
        return try autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1600,
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { return nil }
            // ImageIO has already applied all EXIF rotations and mirrors exactly once.
            let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
            let faces = VNDetectFaceRectanglesRequest()
            try configureSimulator(faces)
            try handler.perform([faces])
            try Task.checkCancellation()
            let boxes = (faces.results ?? []).map { ($0.boundingBox, $0.confidence) }
            if let face = CropSubject.select(faces: boxes, saliency: []) { return face }
            let salient = VNGenerateAttentionBasedSaliencyImageRequest()
            try configureSimulator(salient)
            try handler.perform([salient])
            try Task.checkCancellation()
            return CropSubject.select(faces: [], saliency: (salient.results?.first?.salientObjects ?? []).map { ($0.boundingBox, $0.confidence) })
        }
    }
}
