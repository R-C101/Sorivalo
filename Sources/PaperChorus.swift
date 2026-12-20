import Cocoa

/// Plan the whole strip before its first fold opens. The word positions come
/// from the score, so a seek never leaves a fragment from an earlier line.
struct PaperRibbon {
    let words: [String]
    let visible: Int
    let first: Int
    let together: Bool

    init(_ cues: [Cue], at index: Int) {
        let cue = cues[index]
        together = cue.lineOnly
        // Keep the number of visible folds bounded for unusually long lines.
        let capacity = 12
        if cue.lineOnly {
            let parts = cue.line.split(whereSeparator: \.isWhitespace)
            let group = max(1, (parts.count + capacity - 1) / capacity)
            words = stride(from: 0, to: parts.count, by: group).map {
                parts[$0..<min(parts.count, $0 + group)].joined(separator: " ")
            }
            first = index
            visible = words.count
        } else {
            var start = index
            while start > 0 && cues[start - 1].row == cue.row { start -= 1 }
            var end = index + 1
            while end < cues.count && cues[end].row == cue.row { end += 1 }
            let count = end - start
            let pages = (count + capacity - 1) / capacity
            let size = (count + pages - 1) / pages
            let page = start + ((index - start) / size) * size
            first = page
            words = cues[page..<min(end, page + size)].map(\.text)
            visible = index - page + 1
        }
    }

    /// Balance by actual glyph width, including the blank margins at the folds.
    static func rows(_ widths: [Double]) -> [Range<Int>] {
        var remaining = widths.reduce(0, +)
        let n = min(widths.count, max(1, min(3, Int(ceil(remaining / 815)))))
        var rows = [Range<Int>]()
        var start = 0
        for row in 0..<n {
            let target = remaining / Double(n - row)
            var end = start + 1
            var sum = widths[start]
            while end < widths.count - (n - row - 1) {
                if row + 1 < n && sum + widths[end] * 0.5 > target { break }
                sum += widths[end]
                end += 1
            }
            rows.append(start..<end)
            remaining -= sum
            start = end
        }
        return rows
    }
}

extension Stage {
    func paperChorus(
        _ c: CGContext, _ f: Frame, _ line: Phrase, _ area: CGRect, scale: Double, overlay: Bool
    ) {
        let cues = f.score.cues
        let ribbon = PaperRibbon(cues, at: line.index)
        let entry = ribbon.first == line.first ? line.arrival : line.wordArrival
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.translateBy(x: area.midX, y: overlay ? area.minY + 134 * scale : area.midY)
        if entry < 1 && ribbon.first > 0 && (ribbon.first == line.first || line.index == ribbon.first) {
            c.saveGState()
            c.translateBy(x: 0, y: 82 * scale * entry)
            c.setAlpha(1 - entry)
            drawRibbon(c, PaperRibbon(cues, at: ribbon.first - 1), area, scale, progress: 1)
            c.restoreGState()
        }
        let arriving = ribbon.first == line.first ? entry : 1
        c.translateBy(x: 0, y: -42 * scale * (1 - arriving))
        drawRibbon(c, ribbon, area, scale, progress: line.wordArrival)
    }

    private func drawRibbon(
        _ c: CGContext, _ ribbon: PaperRibbon, _ area: CGRect, _ scale: Double, progress: Double
    ) {
        guard ribbon.visible > 0, scale > 0 else { return }
        let face = font(52, "AvenirNext-Heavy")
        let widths: [Double] = ribbon.words.map {
            ($0 as NSString).size(withAttributes: [.font: face]).width + 58
        }
        let rows = PaperRibbon.rows(widths)
        let width = rows.map { widths[$0].reduce(0, +) }.max() ?? 1
        let unit = min(scale * 1.12, area.width / (width + 34), area.height / (Double(rows.count) * 145))
        let active = ribbon.visible - 1
        guard let rowIndex = rows.firstIndex(where: { $0.contains(active) }) else { return }
        let newRow = !ribbon.together && rows[rowIndex].lowerBound == active && rowIndex > 0
        let depth = Double(rowIndex) - (newRow ? 1 - progress : 0)
        let paper = rgb(0xfff6e8)
        let ink = rgb(0x151223)
        let palette = sleeve.colors
        let opening = 0.12 + 0.88 * sin(progress * .pi / 2)
        c.saveGState()
        defer { c.restoreGState() }
        c.scaleBy(x: unit, y: unit)
        for (row, range) in rows.prefix(rowIndex + 1).enumerated() {
            let indices = range.prefix { $0 <= active }
            func spread(_ i: Int) -> Double { ribbon.together || i == active ? opening : 1 }
            let span = indices.reduce(0.0) { $0 + widths[$1] * spread($1) }
            let y = (depth / 2 - Double(row)) * 140
            var x = -span / 2 + 8
            var joint: CGPoint?
            for i in indices {
                let wide = spread(i)
                let faceWidth = (widths[i] - 16) * wide
                let direction = i.isMultiple(of: 2) ? 1.0 : -1.0
                let tilt = direction * min(14, faceWidth * 0.052)
                let lift = direction * (1 - wide) * 30
                let base = y + direction * 7
                let left = CGPoint(x: x, y: base - tilt)
                let right = CGPoint(x: x + faceWidth, y: base + tilt + lift)
                let distance =
                    ribbon.together
                    ? Double(active - i) / Double(max(1, active))
                    : min(1, max(0, Double(active - i) - 1 + progress) / 2.6)
                let hue = palette.tint(distance)
                let tint = hue.blended(withFraction: 0.62 - 0.13 * distance, of: paper) ?? paper
                let shadow = hue.blended(withFraction: 0.64, of: ink) ?? ink

                // Share both vertices across each crease. The narrow reverse
                // face remains attached as the next panel swings into view.
                paperFace(
                    c, from: joint ?? CGPoint(x: x - 15, y: left.y - 14), to: left,
                    color: shadow, front: false)
                paperFace(c, from: left, to: right, color: tint, front: true)
                c.saveGState()
                c.translateBy(x: x + faceWidth / 2, y: (left.y + right.y) / 2)
                // Project the ink in the plane of the paper, including when a
                // narrow fold is almost edge-on. Rotation alone spills letters.
                c.concatenate(
                    CGAffineTransform(
                        a: wide, b: (right.y - left.y) / (widths[i] - 16),
                        c: 0.14 * (1 - wide), d: 1, tx: 0, ty: 0))
                let w = widths[i] - 36
                label(
                    ribbon.words[i], CGRect(x: -w / 2, y: 1, width: w, height: 0), 52, ink,
                    "AvenirNext-Heavy", align: .center)
                c.restoreGState()
                joint = right
                x += widths[i] * wide
                if i == indices.last {
                    paperFace(
                        c, from: right, to: CGPoint(x: right.x + 15, y: right.y - 14),
                        color: shadow, front: false)
                }
            }
        }
    }

    private func paperFace(
        _ c: CGContext, from left: CGPoint, to right: CGPoint, color: Color, front: Bool
    ) {
        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: left.x - 6, y: left.y - 42), CGPoint(x: left.x + 6, y: left.y + 42),
            CGPoint(x: right.x + 6, y: right.y + 42), CGPoint(x: right.x - 6, y: right.y - 42),
        ])
        path.closeSubpath()
        c.saveGState()
        defer { c.restoreGState() }
        c.addPath(path)
        c.clip()
        let shine = color.blended(withFraction: front ? 0.32 : 0.12, of: .white) ?? color
        let dark = color.blended(withFraction: front ? 0.13 : 0.4, of: .black) ?? color
        c.drawLinearGradient(
            gradient([shine, color, dark], [0, 0.28, 1]), start: left, end: right,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.setStrokeColor(Color.white.withAlphaComponent(front ? 0.53 : 0.14).cgColor)
        c.setLineWidth(2)
        c.addPath(path)
        c.strokePath()
    }
}
