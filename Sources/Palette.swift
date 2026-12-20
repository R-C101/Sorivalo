import Cocoa

enum VisualColors: String, CaseIterable {
    case album = "Album cover"
    case neon = "Neon"
    case sunset = "Sunset"
    case ocean = "Ocean"
    case silver = "Silver"

    case custom = "Custom"

    func palette(for album: Palette, custom: Palette) -> Palette {
        switch self {
        case .album: return album
        case .custom: return custom
        case .neon: return .neon
        case .sunset: return .sunset
        case .ocean: return .ocean
        case .silver: return .silver
        }
    }
}

/// Three stops sampled once per cover. Cache the gradient so the drawing
/// loops don't need to create and blend NSColors for every bar every frame.
struct Palette {
    static let neon = Palette(rgb(0xfe46bc), rgb(0xa473ff), rgb(0x47e7ff))
    static let sunset = Palette(rgb(0xffcd73), rgb(0xff6946), rgb(0xf94897))
    static let ocean = Palette(rgb(0x4fffd6), rgb(0x37c9ff), rgb(0x697bff))
    static let silver = Palette(rgb(0xffffff), rgb(0xd9dce2), rgb(0x90959e))

    let id = UUID()
    let hot: Color, middle: Color, cool: Color
    private let ramp: [Color]

    init(_ a: Color, _ b: Color, _ c: Color) {
        hot = a
        middle = b
        cool = c
        ramp = (0...64).map { i in
            let t = CGFloat(i) / 32
            if i == 0 { return a }
            if i == 32 { return b }
            if i == 64 { return c }
            return t < 1 ? a.blended(withFraction: t, of: b) ?? a : b.blended(withFraction: t - 1, of: c) ?? c
        }
    }

    func tint(_ position: CGFloat) -> Color {
        ramp[max(0, min(64, Int((position * 64).rounded())))]
    }

    static func sample(_ thumbnail: CGImage) -> Palette {
        struct Bin {
            var weight = 0.0
            var hue = 0.0, saturation = 0.0
            var color: Color {
                Color(
                    calibratedHue: hue / weight, saturation: min(0.94, saturation / weight * 1.12),
                    brightness: 1, alpha: 1)
            }
        }
        let rep = NSBitmapImageRep(cgImage: thumbnail)
        var bins = [Bin](repeating: Bin(), count: 36)
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.6,
                    color.saturationComponent > 0.12, color.brightnessComponent > 0.12
                else { continue }
                let i = min(35, Int(color.hueComponent * 36))
                let weight = color.saturationComponent * color.brightnessComponent
                bins[i].weight += weight
                bins[i].hue += color.hueComponent * weight
                bins[i].saturation += color.saturationComponent * weight
            }
        }
        let sorted = bins.indices.filter { bins[$0].weight > 0 }.sorted { bins[$0].weight > bins[$1].weight }
        guard let first = sorted.first else { return .silver }
        var chosen = [first]
        for index in sorted.dropFirst() {
            guard bins[index].weight >= 0.045 * bins[first].weight else { break }
            if chosen.allSatisfy({ (3...33).contains(abs(index - $0)) }) { chosen.append(index) }
            if chosen.count == 3 { break }
        }
        let a = bins[first].color
        // A single-hue cover stays in the same hue family.
        let b = chosen.count > 1 ? bins[chosen[1]].color : a.blended(withFraction: 0.74, of: .white) ?? .white
        let middle = chosen.count > 2 ? bins[chosen[2]].color : a.blended(withFraction: 0.5, of: b) ?? a
        return Palette(a, middle, b)
    }
}

/// Store three 24-bit sRGB values. Clamping also handles wide-gamut selections
/// outside sRGB when they arrive from the macOS color panel.
struct CustomColors {
    static let initial = [0xff9856, 0xf065af, 0x9173ff]
    let values: [Int]
    let palette: Palette

    init(_ saved: [Int]? = nil) {
        let v =
            saved.flatMap { values in
                values.count == 3 && values.allSatisfy { (0...0xffffff).contains($0) } ? values : nil
            } ?? Self.initial
        values = v
        palette = Palette(rgb(v[0]), rgb(v[1]), rgb(v[2]))
    }

    static func value(_ color: NSColor) -> Int? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        func channel(_ x: CGFloat) -> Int { Int((255 * min(1, max(0, x))).rounded()) }
        return channel(c.redComponent) << 16 | channel(c.greenComponent) << 8 | channel(c.blueComponent)
    }

    static func parse(_ input: String) -> Int? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.first == "#" { text.removeFirst() }
        guard text.utf8.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
        return Int(text, radix: 16)
    }
    static func hex(_ value: Int) -> String { String(format: "#%06X", value) }
}
