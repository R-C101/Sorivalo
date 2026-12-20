import Cocoa

extension Stage {
    /// A strip of hinged triangular panes. Each pair shares one moving ridge.
    /// Heights follow individual frequency bins. The kick changes the angle
    /// of the folds together, and treble lights the cut edges.
    func glassEdge(_ c: CGContext, bounds: CGRect, frame: Frame, controls: Bool) {
        let colors = sleeve.colors
        let w = bounds.width
        let h = bounds.height
        let unit = min(w / 1100, h / 650)
        let pulse = frame.reduced ? 0.25 : frame.pulse
        let time = frame.reduced ? 0 : frame.position
        func band(_ i: Int) -> Double {
            frame.reduced ? 0.45 : Double(frame.bands[i])
        }
        func triangle(_ a: CGPoint, _ b: CGPoint, _ d: CGPoint, gloss: Double) {
            c.setAlpha(gloss * frame.brightness)
            c.move(to: a)
            c.addLine(to: b)
            c.addLine(to: d)
            c.closePath()
            c.fillPath()
        }
        for side in 0..<4 {
            c.saveGState()
            let horizontal = side.isMultiple(of: 2)
            let span = horizontal ? w : h
            let count = horizontal ? 32 : 16
            let step = span / CGFloat(count)
            let height = controls && side == 0 ? min(23, 44 * unit) : (horizontal ? 42 : 56) * unit
            c.translateBy(x: (side == 1 || side == 2) ? w : 0, y: side > 1 ? h : 0)
            c.rotate(by: Double(side) * .pi / 2)
            // Each border layer has its own clip. Only visit the panes
            // that can intersect it, plus a neighbor for the shared hinge.
            let clip = c.boundingBoxOfClipPath.insetBy(dx: -3 * unit, dy: -3 * unit)
            guard clip.intersects(CGRect(x: 0, y: 0, width: span, height: height)) else {
                c.restoreGState()
                continue
            }
            let first = max(0, Int(floor(clip.minX / step)) - 1)
            let limit = min(count, Int(ceil(clip.maxX / step)) + 1)
            var last = CGPoint.zero
            for i in first..<limit {
                let u = Double(i + 1) / Double(count)
                let bandIndex = horizontal ? abs(31 - i * 2) : (i * 2 + side) % 32
                let note = band(bandIndex)
                let glint = band(23 + (i + side) % 9)
                let phase = time * 2.7 + Double(i) * 1.72 + Double(side)
                let lean = sin(phase) * (0.09 + 0.15 * note)
                let x = step * CGFloat(i)
                let depth = height * (0.12 + note * 0.56 + pulse * 0.3)
                let peak = CGPoint(x: x + step * (0.51 + lean), y: depth)
                let hinge = CGPoint(x: x + step * 0.53, y: 0)
                let next = CGPoint(x: x + step, y: i == count - 1 ? 0 : depth * (0.21 + 0.2 * glint))
                let tint = colors.tint(0.5 + 0.5 * cos(.pi * (Double(side) + u)))
                c.setFillColor(tint.cgColor)
                triangle(CGPoint(x: x, y: 0), last, hinge, gloss: 0.38)
                triangle(last, hinge, peak, gloss: 0.36 + 0.31 * note + 0.19 * pulse)
                triangle(hinge, peak, next, gloss: 0.17 + 0.19 * glint)
                triangle(hinge, next, CGPoint(x: x + step, y: 0), gloss: 0.64)
                c.setStrokeColor(tint.cgColor)
                c.setAlpha(frame.brightness * (0.46 + 0.52 * pulse))
                c.setLineWidth(max(1, 1.4 * unit))
                c.move(to: last)
                c.addLine(to: peak)
                c.addLine(to: next)
                c.strokePath()
                c.setStrokeColor(Color.white.cgColor)
                c.setAlpha(frame.brightness * (0.15 + 0.54 * glint + 0.21 * pulse))
                c.move(to: hinge)
                c.addLine(to: peak)
                c.strokePath()
                last = next
            }
            c.restoreGState()
        }
    }
}
