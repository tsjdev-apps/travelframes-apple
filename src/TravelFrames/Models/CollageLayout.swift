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

/// Upright source fractions. Zoom is relative to centered aspect fill, never preview points.
struct PhotoCrop: Codable, Hashable, Sendable {
    var x = 0.5
    var y = 0.5
    var zoom = 1.0
    var manual = false
    var analysisPending = true
    var smartX: Double?
    var smartY: Double?

    init(x: Double = 0.5, y: Double = 0.5, zoom: Double = 1, manual: Bool = false) {
        self.x = x; self.y = y; self.zoom = zoom; self.manual = manual
    }
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        x = (try? values.decode(Double.self, forKey: .x)) ?? 0.5
        y = (try? values.decode(Double.self, forKey: .y)) ?? 0.5
        zoom = (try? values.decode(Double.self, forKey: .zoom)) ?? 1
        manual = (try? values.decode(Bool.self, forKey: .manual)) ?? false
        // Explicit older crops have ambiguous provenance: preserve them.
        analysisPending = (try? values.decode(Bool.self, forKey: .analysisPending)) ?? false
        smartX = try? values.decode(Double.self, forKey: .smartX)
        smartY = try? values.decode(Double.self, forKey: .smartY)
    }

    func clamped(source: CGSize, frame: CGSize) -> PhotoCrop {
        guard let base = CollageLayout.crop(source: source, frame: frame) else { return PhotoCrop() }
        var result = self
        result.zoom = zoom.isFinite ? min(6, max(1, zoom)) : 1
        let halfX = base.width / result.zoom / source.width / 2
        let halfY = base.height / result.zoom / source.height / 2
        result.x = min(1 - halfX, max(halfX, x.isFinite ? x : 0.5))
        result.y = min(1 - halfY, max(halfY, y.isFinite ? y : 0.5))
        return result
    }

    func visibleRect(source: CGSize, frame: CGSize) -> CGRect? {
        guard let base = CollageLayout.crop(source: source, frame: frame) else { return nil }
        let crop = clamped(source: source, frame: frame)
        let width = base.width / crop.zoom, height = base.height / crop.zoom
        return CGRect(x: crop.x * source.width - width / 2, y: crop.y * source.height - height / 2,
                      width: width, height: height)
    }

    func panned(translation: CGSize, source: CGSize, frame: CGSize) -> PhotoCrop {
        guard let rect = visibleRect(source: source, frame: frame) else { return self }
        var result = self
        result.x -= translation.width / frame.width * rect.width / source.width
        result.y -= translation.height / frame.height * rect.height / source.height
        result.manual = true
        return result.clamped(source: source, frame: frame)
    }
}

enum CanvasBackground: Codable, CaseIterable, Hashable, Sendable {
    case ivory, white, charcoal, ocean
    case custom(UInt32)

    static let allCases: [Self] = [.ivory, .white, .charcoal, .ocean]

    var title: String {
        switch self {
        case .ivory: "Ivory"
        case .white: "White"
        case .charcoal: "Charcoal"
        case .ocean: "Ocean"
        case .custom: "Custom color"
        }
    }

    /// Fixed, opaque sRGB document content, independent of interface appearance.
    var rgb: (Double, Double, Double) {
        switch self {
        case .ivory: (0.96, 0.94, 0.89)
        case .white: (1, 1, 1)
        case .charcoal: (0.12, 0.13, 0.14)
        case .ocean: (0.12, 0.42, 0.55)
        case .custom(let value): (Double((value >> 16) & 255) / 255, Double((value >> 8) & 255) / 255, Double(value & 255) / 255)
        }
    }

    var hex: String {
        let (r, g, b) = rgb
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, digits.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let value = UInt32(digits, radix: 16) else { return nil }
        self = .custom(value)
    }

    init(red: Double, green: Double, blue: Double) {
        func byte(_ value: Double) -> UInt32 {
            UInt32(((value.isFinite ? min(1, max(0, value)) : 0) * 255).rounded())
        }
        self = .custom(byte(red) << 16 | byte(green) << 8 | byte(blue))
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        switch value {
        case "ivory": self = .ivory
        case "white": self = .white
        case "charcoal": self = .charcoal
        case "ocean": self = .ocean
        default:
            guard let color = Self(hex: value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid sRGB background color")
            }
            self = color
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .ivory: try container.encode("ivory")
        case .white: try container.encode("white")
        case .charcoal: try container.encode("charcoal")
        case .ocean: try container.encode("ocean")
        case .custom: try container.encode(hex)
        }
    }
}

/// Units are 1/1000 canvas width. Bounds retain usable cells even in six.top story.
struct CollageStyle: Codable, Hashable, Sendable {
    static let insetRange = 0.0...80.0
    var spacing = 0.0
    var margin = 0.0
    var radius = 0.0
    var background: CanvasBackground = .ivory

    init(spacing: Double = 0, margin: Double = 0, radius: Double = 0, background: CanvasBackground = .ivory) {
        self.spacing = spacing; self.margin = margin; self.radius = radius; self.background = background
    }
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        spacing = (try? values.decode(Double.self, forKey: .spacing)) ?? 0
        margin = (try? values.decode(Double.self, forKey: .margin)) ?? 0
        radius = (try? values.decode(Double.self, forKey: .radius)) ?? 0
        background = (try? values.decode(CanvasBackground.self, forKey: .background)) ?? .ivory
        self = sanitized
    }
    var sanitized: CollageStyle {
        func bound(_ value: Double, _ upper: Double) -> Double { value.isFinite ? min(upper, max(0, value)) : 0 }
        return CollageStyle(spacing: bound(spacing, Self.insetRange.upperBound), margin: bound(margin, Self.insetRange.upperBound), radius: bound(radius, 100), background: background)
    }
    func rect(_ frame: LayoutFrame, in size: CGSize) -> CGRect {
        let style = sanitized
        let unit = size.width / 1000
        let margin = style.margin * unit, gap = style.spacing * unit / 2
        let content = CGSize(width: max(0, size.width - 2 * margin), height: max(0, size.height - 2 * margin))
        let raw = frame.rect(in: content).offsetBy(dx: margin, dy: margin)
        let left = frame.x > 0 ? gap : 0, top = frame.y > 0 ? gap : 0
        let right = frame.x + frame.width < 1 - 1e-9 ? gap : 0
        let bottom = frame.y + frame.height < 1 - 1e-9 ? gap : 0
        return CGRect(x: raw.minX + left, y: raw.minY + top,
                      width: max(0, raw.width - left - right), height: max(0, raw.height - top - bottom))
    }
    func cornerRadius(in rect: CGRect, canvas: CGSize) -> Double {
        min(sanitized.radius * canvas.width / 1000, min(rect.width, rect.height) / 2)
    }
}

/// Immutable Phase 5 boundary. No selection outlines, tools or other editor chrome.
struct RenderComposition: Sendable {
    let draftID: UUID
    let ratio: CanvasRatio
    let style: CollageStyle
    let cells: [Cell]
    struct Cell: Sendable {
        let asset: PhotoAsset
        let frame: LayoutFrame
        let crop: PhotoCrop
    }
}
