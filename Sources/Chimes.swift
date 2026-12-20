import Cocoa

/// A row of suspended prisms. Give each word a physical location within
/// its phrase, so a fast run of notes plays across a stable instrument.
extension Stage {
    func chimes(
        _ c: CGContext, _ f: Frame, _ line: Phrase, _ area: CGRect, scale: Double, overlay: Bool
    ) {
        guard scale > 0 else { return }
        let unit = min(scale, area.height / 322)
        let time = f.position + f.offset
        let reduced = f.reduced
        let width = min(area.width / unit, 680)
        let cue = line.current
        let palette = sleeve.colors
        let page = (line.index - line.first) / 5
        let start = line.first + page * 5
        let end = min(start + 5, line.last + 1)
        // A line-only source is a chord. Reveal all of its words together.
        // Very long phrases use unlettered glass with a horizontal inscription.
        let words: [String] =
            cue.lineOnly
            ? cue.line.split(whereSeparator: \.isWhitespace).map(String.init)
            : f.score.cues[start..<end].map(\.text)
        let n = min(5, max(3, words.count))
        let inset = (n - min(n, words.count)) / 2
        let step = min(width / Double(n), 150)
        let glass = min(step * 0.79, 106)
        let hasCaption = cue.lineOnly ? words.count > n || words.contains { $0.count > 8 } : f.showWordLine
        let anchor = hasCaption ? 135.0 : 108.0
        let heights = [164.0, 202, 221, 182, 151]
        let offsets = [34.0, 23, 48, 38, 54]

        c.saveGState()
        defer { c.restoreGState() }
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.translateBy(x: area.midX, y: area.midY)
        c.scaleBy(x: unit, y: unit)
        for i in 0..<n {
            let slot = i - inset
            let index = start + slot
            let lettered = words.indices.contains(slot) && words.count <= n
            let active = cue.lineOnly || (index == line.index && lettered)
            let onset = cue.lineOnly || !lettered ? cue.start : f.score.cues[index].start
            let age = time - onset
            let struck = !reduced && age >= 0 && (lettered || cue.lineOnly)
            let tail = struck ? exp(-age * 3.7) : 0
            let motion = struck ? tail * sin(age * 13) : 0
            let frequency = Double(f.bands[3 + i * 6])
            let energy = reduced ? 0 : min(1, max(0, frequency))
            let amount = min(1, (active ? 0.73 : 0.05) + tail * 0.5 + energy * 0.24)
            let hue = palette.tint(Double(i) / Double(n - 1))
            let x = (Double(i) - Double(n - 1) / 2) * step
            let lane = n == 3 ? i + 1 : i
            let thread = offsets[lane]
            let height = heights[lane]
            let tilt = min(0.062, step / 1700)
            let sway = reduced ? 0 : sin(time * 1.9 + Double(i) * 1.85) * 0.008

            c.saveGState()
            c.translateBy(x: x, y: anchor)
            c.rotate(by: sway + (i % 2 == 0 ? tilt : -tilt) * motion)
            c.setLineWidth(1)
            c.setStrokeColor(Color.white.withAlphaComponent(0.55).cgColor)
            c.move(to: .zero)
            c.addLine(to: CGPoint(x: 0, y: -thread - 12))
            c.strokePath()
            c.setFillColor(rgb(0xecdabc).cgColor)
            c.fillEllipse(in: CGRect(x: -2.2, y: -2.2, width: 4.4, height: 4.4))

            c.translateBy(x: 0, y: -thread)
            if amount > 0.3 {
                let p = CGPoint(x: 0, y: -height * 0.58)
                let aura = gradient([hue.withAlphaComponent(0.52 * amount), hue.withAlphaComponent(0)])
                c.drawRadialGradient(
                    aura, startCenter: p, startRadius: 0, endCenter: p, endRadius: glass * 1.12, options: [])
            }
            drawPrism(
                c, width: glass, height: height, hue: hue, intensity: amount,
                glint: reduced ? 0.42 : 0.48 + 0.34 * cos(time * 2.1 + Double(i)) + 0.08 * energy)
            if lettered {
                let name = words[slot]
                let fontName = active ? "AvenirNext-Bold" : "AvenirNext-DemiBold"
                let size = active ? 25.0 : 21.0
                let span = (name as NSString).size(withAttributes: [.font: font(size, fontName)]).width
                let fitted = max(12, min(size, size * (glass - 15) / max(1, span)))
                c.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 3, color: Color.black.cgColor)
                let box = CGRect(x: 4 - glass / 2, y: -height * 0.57, width: glass - 8, height: 0)
                label(
                    name, box, fitted, Color.white.withAlphaComponent(active ? 1 : 0.80),
                    fontName, align: .center)
            }
            c.restoreGState()
        }
        if hasCaption {
            c.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: Color.black.cgColor)
            label(
                cue.line, CGRect(x: -width / 2, y: -149, width: width, height: 0),
                overlay ? 26 : 23, .white, "AvenirNext-DemiBold", align: .center, scale: true)
        }
    }

    private func drawPrism(
        _ c: CGContext, width: Double, height: Double, hue: Color, intensity: Double, glint: Double
    ) {
        let side = width / 2
        let edge = side * 0.72
        let shoulder = -side * 0.47
        let base = -height + side * 0.66
        let outline = CGMutablePath()
        outline.move(to: .zero)
        for p in [
            CGPoint(x: side, y: shoulder), CGPoint(x: side, y: base), CGPoint(x: 0, y: -height),
            CGPoint(x: -side, y: base), CGPoint(x: -side, y: shoulder),
        ] { outline.addLine(to: p) }
        outline.closeSubpath()
        c.saveGState()
        c.addPath(outline)
        c.clip()
        c.setFillColor(rgb(0x111629).withAlphaComponent(0.86).cgColor)
        c.fill(CGRect(x: -side, y: -height, width: width, height: height))
        let radiance = gradient(
            [
                .white.withAlphaComponent(0.68), hue.withAlphaComponent(0.6 * intensity),
                hue.withAlphaComponent(intensity * 0.05), hue.withAlphaComponent(intensity * 0.22),
                hue.withAlphaComponent(0.95 * intensity), .white.withAlphaComponent(0.78),
            ], [0, 0.17, 0.47, 0.68, 0.89, 1])
        c.drawLinearGradient(radiance, start: .zero, end: CGPoint(x: 0, y: -height), options: [])
        let cuts = gradient(
            [
                .white.withAlphaComponent(0.66), .white.withAlphaComponent(0.04),
                .black.withAlphaComponent(0.27), .clear, .white.withAlphaComponent(0.29),
                .white.withAlphaComponent(0.02), .white.withAlphaComponent(0.52),
            ], [0, 0.13, 0.14, 0.54, 0.86, 0.87, 1])
        c.drawLinearGradient(cuts, start: CGPoint(x: -side, y: 0), end: CGPoint(x: side, y: 0), options: [])
        let y = shoulder + (base - shoulder) * glint
        let streak = gradient(
            [.clear, .white.withAlphaComponent(0.08 + intensity * 0.13), .clear],
            [0, 0.5, 1])
        c.drawLinearGradient(
            streak, start: CGPoint(x: -6, y: y + 12), end: CGPoint(x: 6, y: y - 12), options: [])
        c.setFillColor(.init(gray: 1, alpha: 0.22 + 0.4 * intensity))
        c.move(to: CGPoint(x: -side, y: base))
        c.addLine(to: CGPoint(x: edge, y: base - 4))
        c.addLine(to: CGPoint(x: 0, y: -height))
        c.fillPath()
        c.setFillColor(hue.withAlphaComponent(0.42).cgColor)
        c.move(to: .zero)
        c.addLine(to: CGPoint(x: -side, y: shoulder))
        c.addLine(to: CGPoint(x: side, y: shoulder))
        c.fillPath()
        c.restoreGState()
        c.setStrokeColor(Color.white.withAlphaComponent(0.38 + 0.32 * intensity).cgColor)
        c.setLineWidth(0.85)
        c.addPath(outline)
        c.strokePath()
        c.setFillColor(rgb(0xf5e2c1).cgColor)
        c.fillEllipse(in: CGRect(x: -4, y: -11, width: 8, height: 8))
        c.setFillColor(rgb(0x242233).cgColor)
        c.fillEllipse(in: CGRect(x: -2, y: -9, width: 4, height: 4))
    }
}
