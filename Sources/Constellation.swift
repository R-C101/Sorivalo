import Cocoa

/// Stable layout for a phrase. Reserve a region for every future word before
/// revealing the first one, so existing stars never jump when the next arrives.
struct Constellation {
    struct Star {
        let word: String
        let point: CGPoint
        let size: CGSize
        let reveal: Double
        let emphasis: Double
    }

    let stars: [Star]

    init(_ phrase: Phrase, score: Score, area: CGRect, time: Double, reduced: Bool) {
        guard !area.isEmpty else {
            stars = []
            return
        }
        let lineOnly = phrase.current.lineOnly
        let wide = area.width > 2.05 * area.height
        let pageSize = wide ? 10 : 9
        let begin: Int
        let words: [String]
        if lineOnly {
            // A line timestamp does not tell us when each word was sung.
            // Reveal the whole pattern together, without inventing a vocal clock.
            begin = phrase.first
            let tokens = phrase.current.line.split(whereSeparator: \.isWhitespace)
            let stride = max(1, (tokens.count + 17) / 18)
            words = Swift.stride(from: 0, to: tokens.count, by: stride).map {
                tokens[$0..<min(tokens.count, $0 + stride)].joined(separator: " ")
            }
        } else {
            // Carry the last star into the next group for unusually long rows.
            let relative = phrase.index - phrase.first
            let page = max(0, relative - 1) / (pageSize - 1)
            begin = phrase.first + page * (pageSize - 1)
            let end = min(phrase.last + 1, begin + pageSize)
            words = score.cues[begin..<end].map(\.text)
        }
        guard !words.isEmpty else {
            stars = []
            return
        }

        let count = words.count
        let columns = Int(ceil(sqrt(Double(count) * (wide ? 2.0 : 1))))
        let rows = (count + columns - 1) / columns
        let height = area.height / CGFloat(rows)
        let visible = lineOnly ? count : phrase.index - begin + 1
        // Integer noise is repeatable across process launches, unlike hashValue.
        var seed = UInt64(truncatingIfNeeded: begin) &+ 1
        for byte in phrase.current.line.utf8.prefix(24) {
            seed = seed &* 31 &+ UInt64(byte)
        }
        func noise() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(seed >> 32) / CGFloat(UInt32.max) - 0.5
        }

        let firstSlope: CGFloat = noise() > 0 ? 1 : -1
        var nodes: [Star] = []
        nodes.reserveCapacity(visible)
        for i in 0..<visible {
            let row = i / columns
            let rowCount = min(columns, count - row * columns)
            let column = lineOnly || row.isMultiple(of: 2) ? i % columns : rowCount - 1 - i % columns
            let width = area.width / CGFloat(rowCount)
            let dx = count == 1 ? 0 : noise() * 0.12
            // Alternate high and low points of the path. Use the spare space
            // above short rays for larger angles on sparse lines.
            let diameter = min(width * 0.85, area.width * 0.54, height * 1.45)
            let size = CGSize(width: diameter, height: min(height * 0.68, diameter))
            let slope = i.isMultiple(of: 2) ? firstSlope : -firstSlope
            let margin = 0.48 - 0.5 * size.height / height
            let dy = count == 1 ? 0 : slope * margin * (0.74 + noise() * 0.52)
            let center = CGPoint(
                x: area.minX + (CGFloat(column) + 0.5 + dx) * width,
                y: area.maxY - (CGFloat(row) + 0.5 + dy) * height)
            let age = time - score.cues[lineOnly ? begin : begin + i].start
            let reveal = reduced ? 1 : 1 - pow(max(0, 1 - age / 0.24), 3)
            let active = lineOnly || i == visible - 1
            let release = reduced ? 0 : max(0, 1 - (time - phrase.current.end) / 0.14)
            let emphasis = phrase.isHeld ? release : 1
            let tail = i == visible - 2 && !lineOnly ? 1 - phrase.wordArrival : 0
            nodes.append(
                Star(
                    word: words[i], point: center, size: size, reveal: reveal,
                    emphasis: active ? emphasis : tail))
        }
        stars = nodes
    }
}

extension Stage {
    /// Eight tapered rays with a generous, dark center for the word.
    private static let starPath: CGPath = {
        let path = CGMutablePath()
        for i in 0..<16 {
            let angle = CGFloat(i) * .pi / 8
            let radius: CGFloat = i.isMultiple(of: 4) ? 1 : (i.isMultiple(of: 2) ? 0.85 : 0.61)
            let p = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }()

    func drawConstellation(_ c: CGContext, frame: Frame, phrase: Phrase, in area: CGRect, overlay: Bool) {
        let time = frame.position + frame.offset
        let chart = Constellation(phrase, score: frame.score, area: area, time: time, reduced: frame.reduced)
        let nodes = chart.stars
        guard !nodes.isEmpty else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let palette = sleeve.colors
        let unit = min(area.width / 520, area.height / 350)
        let hit = frame.reduced ? 0 : frame.pulse

        // Trace from the previously sung star as the new word arrives.
        for i in nodes.indices.dropFirst() {
            let node = nodes[i]
            let start = nodes[i - 1].point
            let tip = CGPoint(
                x: start.x + (node.point.x - start.x) * node.reveal,
                y: start.y + (node.point.y - start.y) * node.reveal)
            let tint = palette.tint(CGFloat(i % 4) / 3)
            c.move(to: start)
            c.addLine(to: tip)
            c.setLineWidth(max(1, 1.5 * unit))
            c.setStrokeColor(tint.withAlphaComponent(0.58 + 0.36 * node.emphasis).cgColor)
            c.strokePath()
            if node.reveal < 1 {
                let r = max(1.6, 2.9 * unit)
                c.setFillColor(Color.white.cgColor)
                c.fillEllipse(in: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r))
            }
        }

        for (i, node) in nodes.enumerated() {
            let accent = palette.tint(CGFloat(i % 4) / 3)
            let brightness = node.emphasis
            let k = (0.84 + brightness * (0.14 + 0.04 * hit)) * (0.76 + 0.24 * node.reveal)
            let rx = node.size.width * 0.5 * k
            let ry = node.size.height * 0.5 * k
            c.saveGState()
            c.translateBy(x: node.point.x, y: node.point.y)
            c.setAlpha(0.52 + 0.48 * node.reveal)

            var transform = CGAffineTransform(scaleX: rx, y: ry)
            guard let shape = Self.starPath.copy(using: &transform) else {
                c.restoreGState()
                continue
            }
            if brightness > 0 || overlay {
                let blur = min(14, max(3, ry * 0.35))
                c.setShadow(
                    offset: .zero, blur: blur, color: accent.withAlphaComponent(0.48 + 0.4 * brightness).cgColor
                )
            }
            c.setLineWidth(max(1, unit * (1.1 + 1.3 * brightness)))
            c.setFillColor(rgb(0x160f24).cgColor)
            c.setStrokeColor(accent.withAlphaComponent(0.67 + 0.33 * brightness).cgColor)
            c.addPath(shape)
            c.drawPath(using: .fillStroke)
            c.setShadow(offset: .zero, blur: 0, color: nil)

            let maxWidth = rx * 1.12
            let name = "AvenirNext-Bold"
            let ideal = min(ry * 0.69, rx * 0.46)
            // Scale one fixed-size text run. Animating the point size instead
            // churns Stage's font cache and changes the label's kerning.
            let text = NSAttributedString(
                string: node.word,
                attributes: [
                    .font: font(32, name),
                    .foregroundColor: Color.white.withAlphaComponent(0.89 + 0.11 * brightness),
                ])
            let extent = text.size()
            let factor = min(ideal / 32, maxWidth / max(1, extent.width + 2))
            c.scaleBy(x: factor, y: min(ideal / 32, max(factor, 0.45)))
            text.draw(at: CGPoint(x: -extent.width / 2, y: -extent.height / 2))
            c.restoreGState()
        }
    }
}
