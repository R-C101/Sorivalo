import Cocoa

enum Lighting: String, CaseIterable {
    case pulse = "Pulse"
    case bars = "DJ Bars"
    case strips = "LED Rails"
    case wave = "Ribbon"
    case orbit = "Orbit"
    case corners = "Corners"
    case meter = "Twin VU"
    case stars = "Sparks"
    case glass = "Cut glass"
    case coastline = "Coastline"
    case steady = "Steady"
    case off = "Off"
}

extension Frame {
    func edgeOpacity(overlay: Bool) -> CGFloat {
        let hit = reduced ? 0.24 : pulse
        return brightness * (light == .steady ? 0.72 : (overlay ? 0.25 : 0.32) + 0.68 * hit)
    }

    mutating func updateBands(_ measured: Bands?, tuning: Reactivity = Reactivity()) {
        if let measured {
            let gain = tuning.bandGain(pulse: pulse)
            for i in 0..<32 {
                let v = measured[i] * gain
                bands[i] = v < 0.8 ? v : 1 - 0.2 / (1 + 5 * (v - 0.8))
            }
            return
        }
        for i in 0..<32 {
            let x = Double(i)
            let curve = 0.4 + 0.22 * cos(x * 0.71 + position * 4) + 0.16 * sin(x * 1.61 - position * 7)
            bands[i] = Float(min(1, (curve + 0.2) * (0.38 * tuning.sensitivity + 0.81 * pulse)))
        }
    }
}

extension Stage {
    func edgeTexture(aspect ratio: Double, height: Int = 600) -> CGImage {
        if let rim, abs(aspect - ratio) <= 0.08 && rim.height == height { return rim }
        aspect = ratio
        let texture = sleeve.rim(min(5, max(0.2, ratio)), height: height)
        rim = texture
        return texture
    }

    func lighting(_ c: CGContext, _ b: CGRect, _ f: Frame, overlay: Bool, controls: Bool) {
        guard f.light != .off else { return }
        c.saveGState()
        defer { c.restoreGState() }
        let w = b.width
        let h = b.height
        let unit = min(w / 1100, h / 650)
        let t = f.reduced ? 0 : f.position
        let hit = f.reduced ? 0.24 : f.pulse
        let a = sleeve.hot
        let z = sleeve.cool
        let palette = sleeve.colors
        func tint(_ x: CGFloat) -> Color { palette.tint(x) }
        func level(_ i: Int) -> Double { f.reduced ? 0.36 : min(1, max(0, Double(f.bands[i]))) }
        func haze(_ at: CGPoint, _ radius: Double, _ color: Color) {
            let g = gradient(
                [color.withAlphaComponent(0.84), color.withAlphaComponent(0.22), color.withAlphaComponent(0)],
                [0, 0.42, 1])
            c.drawRadialGradient(
                g, startCenter: at, startRadius: 0, endCenter: at, endRadius: radius, options: [])
        }
        let clip = c.boundingBoxOfClipPath
        c.setAlpha(f.brightness)
        switch f.light {
        case .pulse, .steady:
            c.setAlpha(f.edgeOpacity(overlay: overlay))
            c.draw(edgeTexture(aspect: w / h), in: b)
        case .bars, .strips:
            let vertical = f.light == .strips
            let step = (vertical ? h : w) / 64
            let ceiling = vertical ? min(0.082 * w, 98 * unit) : (controls && !overlay ? 24 : 0.085 * h)
            for n in 0..<64 {
                let i = n < 32 ? 31 - n : n - 32
                let color = tint(Double(i) / 31)
                let length = 2 + ceiling * level(i)
                let p = (CGFloat(n) + 0.5) * step
                c.setFillColor(color.cgColor)
                if vertical {
                    for k in 0..<max(1, Int(length / 5)) {
                        let dx = CGFloat(k) * 5
                        for x in [dx, w - dx - 3.5] {
                            c.fill(CGRect(x: x, y: p - step * 0.35, width: 3.5, height: step * 0.70))
                        }
                    }
                } else {
                    let bw = step * 0.64
                    let path = CGPath(
                        roundedRect: CGRect(x: p - bw / 2, y: -4, width: bw, height: length + 4),
                        cornerWidth: 3, cornerHeight: 3, transform: nil)
                    c.addPath(path)
                    c.fillPath()
                    c.setFillColor(color.withAlphaComponent(0.75).cgColor)
                    let top = controls && !overlay ? 2 + 38 * unit * level(i) : length
                    c.fill(CGRect(x: p - bw / 2, y: h - top, width: bw, height: top))
                }
            }
        case .wave:
            for side in [0, 1] {
                let margin = 46 * unit + 3
                if side == 0 ? clip.minY > margin : clip.maxY < h - margin { continue }
                for k in 0..<3 {
                    let path = CGMutablePath()
                    for n in 0...256 {
                        let x = Double(n) / 256
                        let v = x * 31
                        let i = Int(v)
                        let energy = level(i) + (v - Double(i)) * (level(min(31, i + 1)) - level(i))
                        let bend = sin(x * 17 + t * 2.5 + Double(k) * 0.85)
                        let wave = 4 + (5 + energy * 25 + 14 * hit) * (1 + 0.62 * bend)
                        let d = min(side == 0 && controls ? 24 : 46 * unit, wave * unit)
                        let p = CGPoint(x: x * w, y: side == 0 ? d : h - d)
                        if n == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    c.addPath(path)
                    c.setLineWidth(1.5 + CGFloat(k) * 0.55)
                    c.setStrokeColor(tint(Double(k) / 2).withAlphaComponent(0.85).cgColor)
                    c.strokePath()
                }
            }
        case .orbit:
            for j in 0..<2 {
                for n in 0...13 {
                    let p = b.perimeter(t / 10 + Double(j) / 2 - Double(n) * 0.012)
                    c.setAlpha(f.brightness * (1 - Double(n) / 14) * 0.75)
                    haze(p, h * (0.095 + 0.15 * hit), j == 0 ? a : z)
                }
            }
        case .corners:
            for p in [CGPoint.zero, CGPoint(x: w, y: h), CGPoint(x: w, y: 0), CGPoint(x: 0, y: h)] {
                haze(p, h * (0.19 + 0.34 * hit), (p.x == 0) == (p.y == 0) ? a : z)
            }
        case .meter:
            for k in 0..<2 {
                let peak = (0..<16).map { level($0 + 16 * k) }.max() ?? 0
                for n in 0..<48 {
                    let u = Double(n) / 48
                    c.setFillColor(tint(u).withAlphaComponent(u < peak ? 1 : 0.13).cgColor)
                    c.fill(
                        CGRect(
                            x: k == 0 ? 5 : w - 21 * unit - 5, y: h * u + 2, width: 21 * unit, height: h / 65))
                }
            }
        case .stars:
            for i in 0..<(f.resolution == .economy ? 85 : 160) {
                let x = Double(i)
                let d = (x * 0.37 + t * 0.27).truncatingRemainder(dividingBy: 1)
                let p = b.perimeter(x * 0.618 + t * 0.015)
                let radius = (0.6 + level(i % 32) * 3.5 + 2.2 * hit) * unit
                let px = p.x + (w * 0.5 - p.x) * d * 0.17
                let py = p.y + (h * 0.5 - p.y) * d * 0.17
                guard clip.insetBy(dx: -radius, dy: -radius).contains(CGPoint(x: px, y: py)) else { continue }
                c.setFillColor(tint((sin(x) + 1) * 0.5).withAlphaComponent(1 - d).cgColor)
                c.fillEllipse(in: CGRect(x: px - radius, y: py - radius, width: 2 * radius, height: 2 * radius))
            }
        case .coastline: drawCoastline(c, b, f, controls: controls && !overlay)
        case .glass: glassEdge(c, bounds: b, frame: f, controls: controls && !overlay)
        case .off: break
        }
    }
}

extension CGRect {
    fileprivate func perimeter(_ part: Double) -> CGPoint {
        let d = (part - floor(part)) * 2 * (width + height)
        if d < width { return CGPoint(x: d, y: 0) }
        if d < width + height { return CGPoint(x: width, y: d - width) }
        if d < 2 * width + height { return CGPoint(x: 2 * width + height - d, y: height) }
        return CGPoint(x: 0, y: 2 * (width + height) - d)
    }
}

/// Orbit and Corners reuse two small textures for the entire song. Core Animation
/// moves and scales the sprites, avoiding a full-screen bitmap on every beat.
final class EdgeHalos {
    private var lamps: [CALayer] = []

    private static func texture(_ color: Color) -> CGImage {
        bitmap(160, 160) { context in
            let gradient = gradient(
                [color.withAlphaComponent(0.84), color.withAlphaComponent(0.22), color.withAlphaComponent(0)],
                [0, 0.42, 1])
            let center = CGPoint(x: 80, y: 80)
            context.drawRadialGradient(
                gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 80, options: [])
        }
    }

    func remove() {
        for lamp in lamps { lamp.removeFromSuperlayer() }
        lamps.removeAll()
    }

    func install(on parent: CALayer, frame: Frame, sleeve: Sleeve) {
        remove()
        let orbit = frame.light == .orbit
        let count = orbit ? (frame.resolution == .economy ? 7 : 14) : 2
        for color in [sleeve.hot, sleeve.cool] {
            let texture = Self.texture(color)
            for index in 0..<count {
                let lamp = CALayer()
                lamp.contents = texture
                if orbit { lamp.opacity = 0.75 * (1 - Float(index) / Float(count)) }
                parent.addSublayer(lamp)
                lamps.append(lamp)
            }
        }
    }

    func update(in bounds: CGRect, frame: Frame) {
        let orbit = frame.light == .orbit
        let hit = frame.reduced ? 0.24 : frame.pulse
        let time = frame.reduced ? 0 : frame.position
        let radius = (bounds.height * (orbit ? 0.095 + 0.15 * hit : 0.19 + 0.34 * hit)).rounded()
        let size = CGSize(width: 2 * radius, height: 2 * radius)
        for (i, lamp) in lamps.enumerated() {
            if lamp.bounds.size != size { lamp.bounds = CGRect(origin: .zero, size: size) }
            if orbit {
                let count = lamps.count / 2
                let tail = Double(i % count) / Double(count)
                lamp.position = bounds.perimeter(time / 10 + Double(i / count) / 2 - tail * 0.168)
            } else {
                lamp.position = CGPoint(
                    x: (i == 0 || i == 3) ? 0 : bounds.width,
                    y: (i == 0 || i == 2) ? 0 : bounds.height)
            }
        }
    }
}
