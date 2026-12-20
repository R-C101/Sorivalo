import Accelerate
import Cocoa

typealias Color = NSColor
func rgb(_ value: Int) -> Color {
    Color(
        srgbRed: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
        blue: Double(value & 255) / 255, alpha: 1)
}

func bitmap(_ width: Int, _ height: Int, draw: (CGContext) -> Void) -> CGImage {
    let c = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    draw(c)
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()!
}

func gradient(_ colors: [Color], _ stops: [CGFloat]? = nil) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors.map(\.cgColor) as CFArray,
        locations: stops)!
}

/// Serialize large decodes across sources. A rapid skip cancels queued
/// work before it allocates a thumbnail, including at native resolution.
actor ArtworkDecoder {
    static let shared = ArtworkDecoder()

    func sleeve(_ data: Data, limit: Int) -> Sleeve? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool {
            guard let image = Artwork.decode(data, maxPixels: limit), !Task.isCancelled else { return nil }
            return Sleeve(image)
        }
    }
}

enum Artwork {
    /// Decode away from the first draw, which can otherwise stall on a 4K cover.
    static func decode(_ data: Data, maxPixels: Int) -> CGImage? {
        guard data.count > 32, data.count <= 32_000_000,
            let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // Original landscape used only for the silent sample.
    static let landscape = bitmap(1024, 1024) { c in
        var seed: UInt64 = 7293
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Double(seed >> 32) / Double(UInt32.max)
        }
        let sky = [0x481b56, 0xc23a66, 0xff744d, 0xffc576, 0xffdec2].map(rgb)
        c.drawLinearGradient(
            gradient(sky), start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 0, y: 316),
            options: .drawsAfterEndLocation)
        let sun = CGPoint(x: 604, y: 548)
        c.drawRadialGradient(
            gradient([rgb(0xffb667), rgb(0xff512b).withAlphaComponent(0)]),
            startCenter: sun, startRadius: 100, endCenter: sun, endRadius: 530, options: [])
        c.setFillColor(rgb(0xfff3c3).cgColor)
        c.fillEllipse(in: CGRect(x: 425, y: 369, width: 358, height: 358))
        for i in 0..<85 {
            let x = 1160 * random() - 148
            let y = 400 + 480 * random()
            c.setFillColor(rgb(0xffb998).withAlphaComponent(random() * 0.18).cgColor)
            c.fillEllipse(in: CGRect(x: x, y: y, width: 20 + random() * 320, height: random() * 4))
        }
        for (i, tint) in [0xef7057, 0xd0485c, 0x9d3152, 0x60204a, 0x391639, 0x20132f].enumerated() {
            let a = Double(i)
            let ridge = CGMutablePath()
            ridge.move(to: .zero)
            var jitter = 0.0
            for x in 0...1024 {
                let u = Double(x) / 1024
                jitter = 0.93 * jitter + (random() - 0.5) * 5
                let edge = i % 2 == 0 ? u : (1 - u)
                var y = 411 - a * 34 + (160 + 26 * a) * pow(edge, 3) + 47 * sin(12 * u + a * 1.7)
                y += 15 * sin(31 * u + 3 * a) + 6 * sin(80 * u + a) + jitter
                ridge.addLine(to: CGPoint(x: Double(x), y: y))
            }
            ridge.addLine(to: CGPoint(x: 1024, y: 0))
            ridge.closeSubpath()
            c.addPath(ridge)
            c.setFillColor(rgb(tint).cgColor)
            c.fillPath()
        }
        c.drawLinearGradient(
            gradient([0xff896d, 0xbd3459, 0x401639, 0x140d21].map(rgb)),
            start: CGPoint(x: 0, y: 191), end: .zero, options: [])
        for _ in 0..<3100 {
            let u = random()
            let x = 604 + (random() - 0.5) * (150 + 850 * u)
            c.setFillColor(
                rgb(random() < 0.65 ? 0xffbb8c : 0x371130).withAlphaComponent(random() * 0.65 * (1 - u)).cgColor
            )
            c.fill(CGRect(x: x, y: 190 * (1 - u), width: random() * 75, height: 1 + random() * 2))
        }
        for i in 0..<2 {
            let path = CGMutablePath()
            path.move(to: .zero)
            for x in 0...1024 {
                let u = Double(x) / 1024
                let y = i == 0 ? 324 - 665 * u + 14 * sin(20 * u) : 258 - 723 * (1 - u) + 10 * sin(19 * u)
                path.addLine(to: CGPoint(x: Double(x), y: max(0, y + random() * 18)))
            }
            path.addLine(to: CGPoint(x: 1024, y: 0))
            path.closeSubpath()
            c.addPath(path)
            c.setFillColor(rgb(0x130e20).cgColor)
            c.fillPath()
        }
        c.setLineWidth(3)
        c.setStrokeColor(rgb(0x461b37).cgColor)
        for (x, y, s) in [(256.0, 659.0, 17.0), (296, 699, 12), (332, 666, 9), (375, 728, 8), (227, 702, 7)] {
            c.move(to: CGPoint(x: x - s, y: y + s * 0.4))
            c.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - s * 0.3, y: y + s * 0.44))
            c.addQuadCurve(
                to: CGPoint(x: x + s, y: y + s * 0.7), control: CGPoint(x: x + s * 0.3, y: y + s * 0.7))
            c.strokePath()
        }
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<1024 {
            for x in 0..<1024 {
                let p = y * c.bytesPerRow + x * 4
                let n = Int((random() + random() - 1) * 21)
                for j in 0...2 { bytes[p + j] = UInt8(clamping: Int(bytes[p + j]) + n) }
            }
        }
    }

    static let placeholder = bitmap(512, 512) { c in
        c.setFillColor(rgb(0x141417).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
        for i in 0...36 {
            let t = Double(i) / 36
            c.setStrokeColor(rgb(0xf5f5f5).blended(withFraction: t, of: rgb(0x777980))!.cgColor)
            c.setLineWidth(4)
            c.strokeEllipse(in: CGRect(x: 62 + 108 * t, y: 58 + 176 * t, width: 280, height: 220))
        }
    }
}

struct Sleeve {
    let cover: CGImage
    let backdrop: CGImage
    let album: Palette
    var scheme: VisualColors = .album
    var custom: Palette = .silver
    var colors: Palette { scheme.palette(for: album, custom: custom) }
    var hot: Color { colors.hot }
    var cool: Color { colors.cool }
    init(_ art: CGImage) {
        cover = art
        let small = bitmap(48, 48) { c in
            c.interpolationQuality = .high
            c.draw(art, in: CGRect(x: 0, y: 0, width: 48, height: 48))
        }
        album = art === Artwork.placeholder ? .silver : Palette.sample(small)
        backdrop = bitmap(48, 48) { c in
            c.draw(small, in: CGRect(x: 0, y: 0, width: 48, height: 48))
            var src = vImage_Buffer(data: c.data!, height: 48, width: 48, rowBytes: c.bytesPerRow)
            let storage = UnsafeMutableRawPointer.allocate(byteCount: 48 * c.bytesPerRow, alignment: 64)
            defer { storage.deallocate() }
            var dst = vImage_Buffer(data: storage, height: 48, width: 48, rowBytes: c.bytesPerRow)
            for _ in 0..<2 {
                vImageBoxConvolve_ARGB8888(&src, &dst, nil, 0, 0, 15, 15, nil, vImage_Flags(kvImageEdgeExtend))
                vImageBoxConvolve_ARGB8888(&dst, &src, nil, 0, 0, 15, 15, nil, vImage_Flags(kvImageEdgeExtend))
            }
        }
    }

    // A small texture is stretched once by the compositor. Distance, corner
    // falloff and x/y trigonometric terms are tabulated before touching pixels.
    func rim(_ aspect: Double, height h: Int) -> CGImage {
        let w = Int(Double(h) * aspect)
        let unit = 400.0 / Double(h)
        let edge = Int(92 / unit) + 1
        let corner = (0..<edge).map { 9 * log1p(exp(-Double($0) * unit / 9)) }
        let opacity = (0..<412).map { n -> Double in
            let d = Double(n) / 4 - 8
            let near = 0.49 * exp(-d / 1.5) + 0.54 * exp(-d / 8)
            return min(1, near + 0.39 * exp(-d / 28)) * max(0, min(1, (92 - d) / 28))
        }
        let xs = (0..<w).map { x -> (Double, Double, Double, Double) in
            let u = Double(x) / Double(w)
            return (cos(4.7 * u), sin(4.7 * u), cos(8 * u), sin(8 * u))
        }
        return bitmap(w, h) { c in
            let p = c.data!.assumingMemoryBound(to: UInt8.self)
            let a = hot.usingColorSpace(.sRGB)!
            let b = cool.usingColorSpace(.sRGB)!
            let aa = [a.redComponent, a.greenComponent, a.blueComponent]
            let bb = [b.redComponent, b.greenComponent, b.blueComponent]
            for y in 0..<h {
                let dy = min(y, h - 1 - y)
                let v = Double(y) / Double(h)
                let cy = cos(3.2 * v)
                let sy = sin(3.2 * v)
                let ck = cos(6 * v)
                let sk = sin(6 * v)
                for x in 0..<w {
                    let dx = min(x, w - 1 - x)
                    let depth = min(dx, dy)
                    guard depth < edge else { continue }
                    let gap = abs(dx - dy)
                    let distance = Double(depth) * unit - (gap < edge ? corner[gap] : 0)
                    let (cx, sx, cw, sw) = xs[x]
                    let mix = 0.5 + 0.49 * (cx * cy - sx * sy)
                    let alpha = opacity[Int((distance + 8) * 4)] * (0.76 + 0.22 * (cw * ck + sw * sk))
                    let index = y * c.bytesPerRow + 4 * x
                    for i in 0..<3 { p[index + i] = UInt8(255 * alpha * (aa[i] * mix + bb[i] * (1 - mix))) }
                    p[index + 3] = UInt8(255 * alpha)
                }
            }
        }
    }
}

func writeIcon() throws {
    func chunk(_ tag: String, _ data: Data) -> Data {
        var size = UInt32(data.count + 8).bigEndian
        return Data(tag.utf8) + withUnsafeBytes(of: &size) { Data($0) } + data
    }
    var chunks = Data()
    let tags = [["icp4", "ic11"], ["icp5", "ic12"], ["ic07", "ic13"], ["ic08", "ic14"], ["ic09", "ic10"]]
    for (index, size) in [16, 32, 128, 256, 512].enumerated() {
        for density in [1, 2] {
            let n = size * density
            let icon = bitmap(n, n) { c in
                c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
                let tile = CGRect(x: 92, y: 92, width: 840, height: 840)
                c.addPath(CGPath(roundedRect: tile, cornerWidth: 190, cornerHeight: 190, transform: nil))
                c.clip()
                c.draw(Artwork.landscape, in: tile)
                c.setStrokeColor(rgb(0xfff8dc).cgColor)
                c.setLineCap(.round)
                c.setLineWidth(31)
                for (i, h) in [28.0, 60, 114, 80, 40].enumerated() {
                    let x = 512.0 + Double(i - 2) * 64
                    c.move(to: CGPoint(x: x, y: 314 - h))
                    c.addLine(to: CGPoint(x: x, y: 314 + h))
                    c.strokePath()
                }
            }
            let png = NSBitmapImageRep(cgImage: icon).representation(using: .png, properties: [:])!
            chunks.append(chunk(tags[index][density - 1], png))
        }
    }
    try chunk("icns", chunks).write(to: URL(fileURLWithPath: ".build/Rimlight.icns"))
}
