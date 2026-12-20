import Cocoa

extension OrbView {
    /// Core Graphics path for machines without a Metal device and offline exports.
    nonisolated static func drawFallback(
        _ c: CGContext, in rect: CGRect, frame: Frame, sleeve: Sleeve, grooves: Bands? = nil,
        subject: CGRect? = nil
    ) {
        guard frame.orb != .off, !rect.isEmpty else { return }
        c.saveGState()
        defer { c.restoreGState() }
        let t = frame.reduced ? 0 : frame.position
        let beat = frame.reduced ? 0.2 : frame.pulse
        let radius = min(rect.width, rect.height) * (0.37 + 0.068 * beat)
        let field = SceneField(rect, subject: subject)
        if frame.orb == .tesla || frame.orb == .lava {
            c.clip(to: rect)
            c.translateBy(x: field.subject.midX, y: field.subject.midY)
            c.scaleBy(x: field.radius, y: field.radius)
            if frame.orb == .tesla {
                drawTesla(c, time: t, beat: beat, frame: frame, colors: sleeve.colors)
            } else {
                var input = OrbInput(frame, sleeve: sleeve)
                input.viewport = field.viewport
                for drop in LavaFlow.drops(input) where drop.z > 0.001 {
                    let r = CGFloat(drop.z)
                    let center = CGPoint(x: CGFloat(drop.x), y: CGFloat(drop.y))
                    let tint = sleeve.colors.tint(max(0, min(1, 0.55 + 0.43 * center.y)))
                    c.drawRadialGradient(
                        gradient(
                            [.white, tint, sleeve.cool, tint, tint.withAlphaComponent(0)],
                            [0, 0.14, 0.59, 0.70, 1]),
                        startCenter: CGPoint(x: center.x - 0.28 * r, y: center.y + 0.38 * r),
                        startRadius: 0, endCenter: center, endRadius: r * 1.45, options: [])
                }
            }
            return
        }
        c.translateBy(x: rect.midX, y: rect.midY)
        if frame.orb == .lathe {
            let scale = min(rect.width, rect.height) * 0.45
            c.scaleBy(x: scale, y: scale)
            drawLathe(c, time: t, frame: frame, colors: sleeve.colors, grooves: grooves)
            return
        }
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
        default: break
        }
        glow(
            CGPoint(x: -0.43, y: 0.63), 0.20,
            [Color.white.withAlphaComponent(0.64), Color.white.withAlphaComponent(0)])
    }

    private nonisolated static func drawLathe(
        _ c: CGContext, time: Double, frame: Frame, colors: Palette, grooves: Bands?
    ) {
        let bands = frame.reduced ? Bands(repeating: 0.25) : frame.bands
        let history = frame.reduced ? bands : grooves ?? bands
        let bass = Double((0..<7).reduce(Float.zero) { $0 + bands[$1] }) / 7
        let high = Double((19..<32).reduce(Float.zero) { $0 + bands[$1] }) / 13
        let pitch = 0.39 + 0.14 * sin(time * 0.36)
        let sp = sin(pitch), cp = cos(pitch)
        c.rotate(by: -0.53 + 0.14 * cos(time * 0.22))
        c.setLineJoin(.round)
        let phase = (time * 8).truncatingRemainder(dividingBy: 1)
        c.setFillColor(rgb(0x090814).withAlphaComponent(0.21).cgColor)
        for i in 0...60 {
            let v = Double(i) / 60
            let age = min(31, max(0, 1 + (1 - v) * 30 - phase))
            let k = min(30, Int(age))
            let note = Double(history[k]) + Double(history[k + 1] - history[k]) * (age - Double(k))
            let shoulder = 0.31 + 0.102 * cos(10 * v - 3.8) - 0.053 * cos(5.8 * v)
            let base = shoulder + 0.161 * note + 0.097 * bass + 0.067 * pow(abs(2 * v - 1), 12)
            let y = (1.46 * v - 0.73) * cp
            let path = CGMutablePath()
            for j in 0..<96 {
                let a = Double(j) * .pi / 48
                let twist = a + 1.63 * v + time * 0.52
                let r = base + 0.042 * cos(4 * twist) + (0.005 + 0.022 * high) * cos(12 * twist)
                let point = CGPoint(x: r * cos(a), y: y - sp * r * sin(a))
                if j == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            let tint = colors.tint(1 - v)
            let rim = i == 0 || i == 60
            c.addPath(path)
            c.setLineWidth(rim ? 0.011 : 0.006)
            c.setStrokeColor(tint.withAlphaComponent(i.isMultiple(of: 2) ? 0.94 : 0.48).cgColor)
            c.drawPath(using: .fillStroke)
            if i.isMultiple(of: 2) {
                c.addPath(path)
                c.setLineWidth(rim ? 0.005 : 0.002)
                c.setStrokeColor(Color.white.withAlphaComponent(0.28 + 0.48 * high).cgColor)
                c.strokePath()
            }
        }
    }

    private nonisolated static func drawTesla(
        _ c: CGContext, time: Double, beat: Double, frame: Frame, colors: Palette
    ) {
        let a = colors.hot
        let b = colors.cool
        let shade = rgb(0x0b0c18)
        c.translateBy(x: 0, y: 0.06)
        c.setLineCap(.round)
        let bounds = c.boundingBoxOfClipPath
        let bolts = CGMutablePath()
        let forks = CGMutablePath()
        for k in 0..<12 {
            let phase = Double(k) * 2 * .pi / 12 - 0.16 * sin(time * 0.53)
            let r0 = 0.30 / sqrt(1 + 4 * pow(sin(phase), 2))
            let strength = frame.reduced ? 0.25 : Double(frame.bands[(k * 11) % 32])
            let seed = Double(k) * 11.63
            let live = 0.5 + 0.5 * sin(seed + time * 3)
            let energy = min(1, 0.65 * beat + 0.79 * strength + 0.31 * live)
            let dx = cos(phase)
            let dy = sin(phase)
            let w = dx < 0 ? -bounds.minX : bounds.maxX
            let h = dy < 0 ? -bounds.minY : bounds.maxY
            let edge = min(w / max(0.001, abs(dx)), h / max(0.001, abs(dy)))
            let reach = max(r0, edge * (0.22 + 0.94 * energy))
            for j in 0...48 {
                let v = Double(j) / 48
                let r = r0 + (reach - r0) * v
                let bend = 0.09 * sin(17 * v + seed + time * 1.7) + 0.045 * sin(35 * v - seed - time * 3)
                let angle = phase + bend + (0.045 + 0.064 * strength) * sin(135 * v + seed + time * 6.5)
                let point = CGPoint(x: r * cos(angle), y: r * sin(angle))
                if j == 0 { bolts.move(to: point) } else { bolts.addLine(to: point) }
                if j == 12 || j == 26 { forks.move(to: point) }
                if (13...23).contains(j) || (27...37).contains(j) {
                    let offset = j < 24 ? Double(j - 12) : Double(26 - j)
                    forks.addLine(
                        to: CGPoint(x: r * cos(angle + 0.019 * offset), y: r * sin(angle + 0.019 * offset)))
                }
            }
        }
        for (width, tint) in [
            (0.041, b.withAlphaComponent(0.23)), (0.014, b), (0.004 + 0.006 * beat, Color.white),
        ] {
            c.setStrokeColor(tint.cgColor)
            c.setLineWidth(width)
            c.addPath(bolts)
            c.strokePath()
            c.setLineWidth(width * 0.42)
            c.addPath(forks)
            c.strokePath()
        }
        c.setFillColor(shade.cgColor)
        let foot = CGRect(x: -0.30, y: -0.70, width: 0.60, height: 0.18)
        c.fillEllipse(in: foot)
        c.setStrokeColor(b.cgColor)
        c.setLineWidth(0.012)
        c.strokeEllipse(in: foot)
        c.fill(CGRect(x: -0.14, y: -0.58, width: 0.28, height: 0.54))
        for j in 0...18 {
            let y = -0.58 + Double(j) * 0.024
            c.setFillColor(shade.cgColor)
            c.setStrokeColor(colors.tint(Double(j) / 18).cgColor)
            c.addEllipse(in: CGRect(x: -0.14, y: y - 0.04, width: 0.28, height: 0.08))
            c.drawPath(using: .fillStroke)
        }
        for (width, tint) in [(0.22, shade), (0.19, b), (0.12, shade), (0.088, a), (0.038, Color.white)] {
            c.setStrokeColor(tint.cgColor)
            c.setLineWidth(width)
            c.strokeEllipse(in: CGRect(x: -0.294, y: -0.105 - width * 0.12, width: 0.588, height: 0.24))
        }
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
