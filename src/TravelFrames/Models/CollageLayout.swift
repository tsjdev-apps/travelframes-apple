import Foundation

enum CanvasRatio: String, Codable, CaseIterable, Identifiable, Sendable {
    case square, portrait, story
    var id: Self { self }
    var aspect: Double {
        switch self { case .square: 1; case .portrait: 4.0 / 5; case .story: 9.0 / 16 }
    }
    var title: String {
        switch self { case .square: "Square 1:1"; case .portrait: "Portrait 4:5"; case .story: "Story 9:16" }
    }
}

/// Top-left origin, normalized canvas coordinates. Shared boundaries are converted
/// together, so adjacent cells meet at the same point/pixel at any rendering size.
struct LayoutFrame: Hashable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    func rect(in size: CGSize) -> CGRect {
        let left = x * size.width, top = y * size.height
        return CGRect(x: left, y: top, width: (x + width) * size.width - left,
                      height: (y + height) * size.height - top)
    }
}

struct LayoutSelection: Codable, Hashable, Sendable {
    var templateID: String
    var assetIDs: [UUID]
}

struct LayoutSuggestion: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let ratio: CanvasRatio
    let frames: [LayoutFrame]
    let assetIDs: [UUID]
    let score: Double
    var selection: LayoutSelection { LayoutSelection(templateID: id, assetIDs: assetIDs) }
}

enum CollageLayout {
    static func retainedFraction(sourceAspect: Double, frameAspect: Double) -> Double {
        guard sourceAspect.isFinite, frameAspect.isFinite, sourceAspect > 0, frameAspect > 0 else { return 0 }
        return min(sourceAspect / frameAspect, frameAspect / sourceAspect)
    }

    /// Uniform centered aspect-fill in upright image coordinates; nil is recoverable.
    static func crop(source: CGSize, frame: CGSize) -> CGRect? {
        guard source.width > 0, source.height > 0, frame.width > 0, frame.height > 0,
              [source.width, source.height, frame.width, frame.height].allSatisfy(\.isFinite) else { return nil }
        let scale = max(frame.width / source.width, frame.height / source.height)
        let width = frame.width / scale, height = frame.height / scale
        return CGRect(x: (source.width - width) / 2, y: (source.height - height) / 2, width: width, height: height)
    }

    static func templates(count: Int) -> [(id: String, name: String, frames: [LayoutFrame])] {
        func grid(_ columns: Int, _ rows: Int) -> [LayoutFrame] {
            (0..<rows).flatMap { row in (0..<columns).map { col in
                LayoutFrame(x: Double(col) / Double(columns), y: Double(row) / Double(rows),
                            width: 1 / Double(columns), height: 1 / Double(rows))
            } }
        }
        func lead(_ details: Int, top: Bool) -> [LayoutFrame] {
            [LayoutFrame(x: 0, y: 0, width: top ? 1 : 0.6, height: top ? 0.6 : 1)] + (0..<details).map { index in
                LayoutFrame(x: top ? Double(index) / Double(details) : 0.6,
                            y: top ? 0.6 : Double(index) / Double(details),
                            width: top ? 1 / Double(details) : 0.4,
                            height: top ? 0.4 : 1 / Double(details))
            }
        }
        switch count {
        case 2: return [("two.columns.v1", "Side by side", grid(2, 1)), ("two.rows.v1", "One above another", grid(1, 2))]
        case 3: return [("three.top.v1", "Large photo on top", lead(2, top: true)),
                        ("three.side.v1", "Large photo on left", lead(2, top: false)),
                        ("three.strips.v1", "Equal vertical strips", grid(3, 1))]
        case 4: return [("four.grid.v1", "Balanced grid", grid(2, 2)),
                        ("four.top.v1", "Large photo on top", lead(3, top: true)),
                        ("four.side.v1", "Large photo on left", lead(3, top: false))]
        case 5:
            var rows: [LayoutFrame] = []
            for row in 0..<2 {
                let columns = Double(row + 2)
                for col in 0..<(row + 2) {
                    rows.append(LayoutFrame(x: Double(col) / columns, y: Double(row) / 2,
                                            width: 1 / columns, height: 0.5))
                }
            }
            let mosaic = [LayoutFrame(x: 0, y: 0, width: 0.6, height: 1)] + grid(2, 2).map {
                LayoutFrame(x: 0.6 + $0.x * 0.4, y: $0.y, width: $0.width * 0.4, height: $0.height)
            }
            return [("five.rows.v1", "Two above three", rows), ("five.mosaic.v1", "Large photo beside four details", mosaic)]
        case 6: return [("six.wide.v1", "Three columns, two rows", grid(3, 2)),
                        ("six.tall.v1", "Two columns, three rows", grid(2, 3)),
                        ("six.top.v1", "Large photo on top", lead(5, top: true))]
        default: return []
        }
    }

    static func suggestions(assets: [PhotoAsset], ratio: CanvasRatio) -> [LayoutSuggestion] {
        templates(count: assets.count).map { template in
            // At most 720 assignments. Stable traversal breaks ties by import order.
            var best = assets.map(\.id), bestScore = -1.0
            func assign(_ remaining: [PhotoAsset], _ ids: [UUID], _ score: Double) {
                if remaining.isEmpty {
                    if score > bestScore + 1e-10 { bestScore = score; best = ids }
                    return
                }
                let frame = template.frames[ids.count]
                for (index, asset) in remaining.enumerated() {
                    var rest = remaining; rest.remove(at: index)
                    let source = asset.displayedHeight > 0 ? Double(asset.displayedWidth) / Double(asset.displayedHeight) : 0
                    assign(rest, ids + [asset.id], score + retainedFraction(sourceAspect: source, frameAspect: frame.width * ratio.aspect / frame.height))
                }
            }
            assign(assets, [], 0)
            return LayoutSuggestion(id: template.id, name: template.name, ratio: ratio, frames: template.frames, assetIDs: best, score: bestScore)
        }.sorted { abs($0.score - $1.score) > 1e-10 ? $0.score > $1.score : $0.id < $1.id }
    }

    static func resolved(assets: [PhotoAsset], ratio: CanvasRatio, selection: LayoutSelection?) -> LayoutSuggestion? {
        if let selection, selection.assetIDs.count == assets.count,
           Set(selection.assetIDs) == Set(assets.map(\.id)),
           let template = templates(count: assets.count).first(where: { $0.id == selection.templateID }) {
            return LayoutSuggestion(id: template.id, name: template.name, ratio: ratio, frames: template.frames,
                                    assetIDs: selection.assetIDs, score: 0)
        }
        return suggestions(assets: assets, ratio: ratio).first
    }
}
