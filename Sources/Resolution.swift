import CoreGraphics

/// Pixel budgets are independent of animation cadence. Always use the scale of
/// the current window, including after dragging it between unequal displays.
enum RenderResolution: String, CaseIterable {
    case economy = "Economy"
    case balanced = "Balanced"
    case high = "High"
    case native = "Native display"

    var orbLimit: CGFloat {
        switch self {
        case .economy: return 576
        case .balanced: return 960
        case .high: return 1440
        case .native: return .greatestFiniteMagnitude
        }
    }
    var coverLimit: Int {
        switch self {
        case .economy: return 1536
        case .balanced: return 2048
        case .high: return 3072
        case .native: return 4096
        }
    }
    private var edgeLimit: CGFloat {
        switch self {
        case .economy: return 960
        case .balanced: return 1920
        case .high: return 2880
        case .native: return .greatestFiniteMagnitude
        }
    }
    func orbPixels(side: CGFloat, backing: CGFloat) -> CGFloat {
        max(1, min(orbLimit, ceil(side * backing)))
    }
    func edgeScale(in bounds: CGRect, backing: CGFloat) -> CGFloat {
        min(backing, edgeLimit / max(1, bounds.width, bounds.height))
    }
    func lyricScale(width: CGFloat, backing: CGFloat) -> CGFloat {
        switch self {
        case .economy: return min(backing, max(1, 1400 / max(1, width)))
        case .balanced: return min(backing, max(1, 2048 / max(1, width)))
        case .high, .native: return backing
        }
    }

    var details: String {
        switch self {
        case .economy: return "Up to 576 px for 3D. Uses less graphics memory."
        case .balanced: return "Up to 960 px for 3D and 1920 px for animated borders."
        case .high: return "Up to 1440 px for 3D, 2880 px for borders and full-resolution lyrics."
        case .native:
            return
                "Uses the display’s pixel density. A full-screen ball on a 4K display can render at 2160 × 2160. Higher GPU load."
        }
    }
}

extension Lighting {
    /// Animated borders have a transparent center. Keep that area out of
    /// the CPU raster path on large displays. Rectangles never overlap.
    func paintRegions(in b: CGRect) -> [CGRect] {
        if self == .coastline {
            return [CGRect(x: b.minX, y: b.minY, width: b.width, height: ceil(0.16 * b.height + 5))]
        }
        let horizontal = self == .bars || self == .wave || self == .glass || self == .stars
        let vertical = self == .strips || self == .meter || self == .glass || self == .stars
        let y = horizontal ? min(floor(b.height / 2), ceil(0.1 * b.height + 5)) : 0
        let x = vertical ? min(floor(b.width / 2), ceil(0.1 * b.width + 5)) : 0
        var result: [CGRect] = []
        if y > 0 {
            result.append(CGRect(x: b.minX, y: b.minY, width: b.width, height: y))
            result.append(CGRect(x: b.minX, y: b.maxY - y, width: b.width, height: y))
        }
        if x > 0 && b.height > 2 * y {
            result.append(CGRect(x: b.minX, y: b.minY + y, width: x, height: b.height - 2 * y))
            result.append(CGRect(x: b.maxX - x, y: b.minY + y, width: x, height: b.height - 2 * y))
        }
        return result
    }
}
