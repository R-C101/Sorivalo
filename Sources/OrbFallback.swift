import Cocoa

extension OrbView {
    /// Core Graphics path for machines without a Metal device and offline exports.
    nonisolated static func drawFallback(_ c: CGContext, in rect: CGRect, frame: Frame, sleeve: Sleeve) {
        guard frame.orb != .off, !rect.isEmpty else { return }
        c.saveGState()
        defer { c.restoreGState() }
        let t = frame.reduced ? 0 : frame.position
        let beat = frame.reduced ? 0.2 : frame.pulse
        let radius = min(rect.width, rect.height) * (0.37 + 0.068 * beat)
        c.translateBy(x: rect.midX, y: rect.midY)
        c.scaleBy(x: radius, y: radius)
        let a = sleeve.hot
        let b = sleeve.cool
        let dark = rgb(0x0d091a)
        if frame.orb == .torus {
            c.scaleBy(x: 1.18, y: 1.18)
            drawTrefoil(c, time: t, frame: frame, colors: sleeve.colors)
            return
        }
        let disk = CGRect(x: -1, y: -1, width: 2, height: 2)
        func glow(_ center: CGPoint, _ size: Double, _ colors: [Color]) {
            c.drawRadialGradient(
                gradient(colors), startCenter: center, startRadius: 0,
                endCenter: center, endRadius: size, options: [])
        }
        glow(.zero, 1.20, [dark, a.withAlphaComponent(0.26), b.withAlphaComponent(0)])
        c.setLineJoin(.round)
        if frame.orb == .ferro {
            let path = CGMutablePath()
            let amplitude = 0.13 + beat * 0.19
            for i in 0...450 {
                let u = Double(i) * 2 * Double.pi / 450
                let r = 0.78 + amplitude * pow(0.5 + 0.5 * sin(22 * u + 2 * t), 4) + 0.04 * cos(7 * u - t)
                let point = CGPoint(x: r * cos(u), y: r * sin(u))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            c.addPath(path)
            c.setLineWidth(0.023)
            c.setStrokeColor(a.cgColor)
            c.strokePath()
            c.addPath(path)
            c.clip()
            let tones = [dark, b, dark, a, Color.white, dark, b, dark]
            c.drawLinearGradient(
                gradient(tones), start: CGPoint(x: -0.43, y: 1.0),
                end: CGPoint(x: 0.35, y: -1.1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            for i in 1...5 {
                c.rotate(by: 0.13 * sin(t + Double(i)))
                c.scaleBy(x: 0.77, y: 0.77)
                c.addPath(path)
                c.setStrokeColor((i % 2 == 0 ? a : Color.white).withAlphaComponent(0.5).cgColor)
                c.strokePath()
            }
            return
        }
        c.addEllipse(in: disk)
        c.setLineWidth(0.024)
        c.setStrokeColor(b.cgColor)
        c.strokePath()
        c.addEllipse(in: disk)
        c.clip()
        c.setFillColor(dark.cgColor)
        c.fill(disk)
        switch frame.orb {
        case .retro:
            c.rotate(by: 0.34 + 0.12 * sin(t))
            c.setLineWidth(0.009)
            for k in 0..<16 {
                let phi = Double(k) * Double.pi / 8 + t * 0.25
                c.setStrokeColor((sin(phi) > 0 ? a : b).cgColor)
                c.beginPath()
                c.move(to: CGPoint(x: 0, y: -1))
                for j in 0...56 {
                    let theta = Double(j) * Double.pi / 56
                    c.addLine(to: CGPoint(x: sin(theta) * cos(phi), y: -cos(theta)))
                }
                c.strokePath()
            }
            for k in 1..<15 {
                let phi = Double(k) * Double.pi / 15
                c.setStrokeColor(b.cgColor)
                c.strokeEllipse(
                    in: CGRect(
                        x: -sin(phi), y: cos(phi) - 0.15 * sin(phi), width: 2 * sin(phi), height: 0.3 * sin(phi)
                    ))
            }
        case .plasma:
            for i in 0..<16 {
                let phase = Double(i) * 2.39996
                let arc = CGMutablePath()
                arc.move(to: .zero)
                for j in 1...44 {
                    let r = Double(j) / 44
                    let phi =
                        phase + 0.22 * t + 0.12 * sin(r * 9 + phase + t) + 0.04 * sin(32 * r - t * 5 + phase)
                    arc.addLine(to: CGPoint(x: r * cos(phi), y: r * sin(phi)))
                }
                c.setStrokeColor(b.withAlphaComponent(0.28).cgColor)
                c.setLineWidth(0.043)
                c.addPath(arc)
                c.strokePath()
                c.setStrokeColor(a.cgColor)
                c.setLineWidth(0.008 + 0.009 * beat)
                c.addPath(arc)
                c.strokePath()
            }
            glow(.zero, 0.35, [.white, a, b.withAlphaComponent(0)])
        case .lava:
            for i in 0..<7 {
                let phi = Double(i) * 2.39996 + t * 0.46
                let x = 0.40 * cos(phi)
                let y = 0.52 * sin(0.70 * t + Double(i) * 3.4)
                let r = 0.26 + 0.12 * sin(phi * 3) + 0.08 * beat
                glow(CGPoint(x: x, y: y), r * 1.8, [a, b, b.withAlphaComponent(0)])
                glow(CGPoint(x: x - 0.10 * r, y: y + 0.15 * r), r, [.white, a, b])
            }
        default: break
        }
        glow(
            CGPoint(x: -0.43, y: 0.63), 0.20,
            [Color.white.withAlphaComponent(0.64), Color.white.withAlphaComponent(0)])
    }

    // Project the same knot used by Metal. Sort only the ribbon segments,
    // then shade across their widths with a small set of reusable gradients.
    private nonisolated static func drawTrefoil(
        _ c: CGContext, time: Double, frame: Frame, colors: Palette
    ) {
        struct Section {
            let left, right: CGPoint
            let depth: Double
            let paint: Int
        }
        let levels = frame.reduced ? Bands(repeating: 0.25) : frame.bands
        func average(_ range: Range<Int>) -> Double {
            range.reduce(0) { $0 + Double(levels[$1]) } / Double(range.count)
        }
        let bass = average(0..<7), mid = average(7..<19), highs = average(19..<32)
        let pitch = 0.28 * sin(time * 0.43) + 0.10 * mid
        let cp = cos(pitch), sp = sin(pitch)
        let lobe = 0.245 + 0.034 * mid
        c.rotate(by: .pi / 2 + time * 0.25)

        let paint = (0...24).map { index -> CGGradient in
            let tint = colors.tint(Double(index) / 24)
            let shade = tint.blended(withFraction: 0.82, of: rgb(0x08061c)) ?? colors.cool
            let sheen = tint.blended(withFraction: 0.68 + highs * 0.28, of: .white) ?? .white
            return gradient([sheen, shade, tint, sheen, tint, shade, tint, shade, sheen],
                            [0, 0.08, 0.21, 0.27, 0.35, 0.62, 0.76, 0.95, 1])
        }
        let sections: [Section] = (0...256).map { i in
            let a = Double(i) * .pi / 128
            let x = 0.46 * cos(2*a) + lobe * cos(a)
            let y = 0.46 * sin(2*a) - lobe * sin(a)
            let z = 0.26 * sin(3*a)
            let dx = -0.92 * sin(2*a) - lobe * sin(a)
            let dy = (0.92 * cos(2*a) - lobe * cos(a)) * cp - 0.78 * cos(3*a) * sp
            let length = max(0.01, hypot(dx, dy))
            let band = (i / 8) % 32
            let energy = Double(levels[band]) + Double(levels[(band+1)%32] - levels[band]) * Double(i%8)/8
            let twist = 3*a - time * 1.2 + 0.7 * mid + 0.92 * energy
            let width = (0.073 + 0.03 * bass + 0.075 * energy) * (0.84 + 0.16 * cos(2*twist))
            let u = -dy * width / length, v = dx * width / length
            let cy = y * cp - z * sp
            return Section(left: CGPoint(x: x-u, y: cy-v), right: CGPoint(x: x+u, y: cy+v),
                           depth: z*cp + y*sp, paint: Int(12+12*cos(2*a + twist)))
        }
        let order = (0..<256).sorted { sections[$0].depth < sections[$1].depth }
        let extensionLength = min(0.016, 0.8 / max(1, hypot(c.ctm.a, c.ctm.b)))
        for i in order {
            let s = sections[i], end = sections[i+1]
            let dx = s.right.y - s.left.y, dy = s.left.x - s.right.x
            let k = extensionLength / max(0.02, hypot(dx, dy))
            c.saveGState()
            c.move(to: s.left)
            c.addLine(to: s.right)
            c.addLine(to: CGPoint(x: end.right.x+dx*k, y: end.right.y+dy*k))
            c.addLine(to: CGPoint(x: end.left.x+dx*k, y: end.left.y+dy*k))
            c.closePath()
            c.clip()
            c.drawLinearGradient(paint[s.paint], start: s.left, end: s.right,
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.setFillColor(Color.black.withAlphaComponent(max(0, 0.22 - s.depth)).cgColor)
            c.fill(c.boundingBoxOfClipPath)
            c.restoreGState()
        }
    }
}
