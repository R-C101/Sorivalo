import Cocoa

private enum FlapBoard {
    // Split on word boundaries without breaking a composed character. Keep
    // joined scripts and unusually long phrases intact for native text shaping.
    static func rows(_ text: String) -> [[Character]] {
        let value = text.uppercased()
        guard value.count <= 64, value.unicodeScalars.allSatisfy({ $0.value < 0x0590 }) else { return [] }
        if value.count <= 12 { return [Array(value)] }
        let words = value.split(whereSeparator: \.isWhitespace)
        let columns = min(17, max(12, (value.count + 1) / 2))
        var rows = [String]()
        for word in words {
            guard word.count <= columns else { return [] }
            if let last = rows.last, last.count + word.count < columns {
                rows[rows.count - 1] += " " + word
            } else {
                rows.append(String(word))
            }
        }
        return rows.count <= 4 ? rows.map { Array($0) } : []
    }

    static func cell(_ rows: [[Character]], row: Int, column: Int, width: Int) -> String {
        guard rows.indices.contains(row) else { return "" }
        let chars = rows[row]
        let i = column - (width - chars.count) / 2
        return chars.indices.contains(i) ? String(chars[i]) : ""
    }
}

extension Stage {
    func departure(
        _ c: CGContext, _ f: Frame, _ line: Phrase, _ area: CGRect, scale: Double, overlay: Bool
    ) {
        let cue = line.current
        let rows = FlapBoard.rows(cue.text)
        let columns = max(7, rows.map(\.count).max() ?? 0)
        let rowCount = max(1, rows.count)
        let pitch = min(
            area.width / Double(columns + 1), 70 * scale,
            area.height / (Double(rowCount) * 1.47 + 1))
        guard pitch > 0 else { return }
        c.saveGState()
        defer { c.restoreGState() }
        let caption = f.showWordLine && !overlay && !cue.lineOnly && cue.line != cue.text && rowCount <= 2
        let center = CGPoint(
            x: area.midX,
            y: overlay
                ? area.minY + pitch * (Double(rowCount) * 0.74 + 0.55)
                : area.midY + (caption ? 24 * scale : 0))
        let panelWidth = rows.isEmpty ? area.width * 0.96 : (Double(columns) + 0.7) * pitch
        let panelHeight = rows.isEmpty ? 2.2 * pitch : (Double(rowCount) * 1.47 + 0.5) * pitch
        let panel = CGRect(
            x: center.x - panelWidth / 2, y: center.y - panelHeight / 2, width: panelWidth,
            height: panelHeight)
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.setFillColor(rgb(0x101115).cgColor)
        c.addPath(
            CGPath(roundedRect: panel, cornerWidth: 0.17 * pitch, cornerHeight: 0.17 * pitch, transform: nil))
        c.fillPath()
        for x in [panel.minX + 0.17 * pitch, panel.maxX - 0.17 * pitch] {
            for y in [panel.minY + 0.16 * pitch, panel.maxY - 0.16 * pitch] {
                c.setFillColor(rgb(0x67696d).cgColor)
                let d = pitch * 0.096
                c.fillEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d))
                c.setStrokeColor(rgb(0x252525).cgColor)
                c.setLineWidth(d * 0.23)
                c.move(to: CGPoint(x: x - d * 0.26, y: y - d * 0.26))
                c.addLine(to: CGPoint(x: x + d * 0.26, y: y + d * 0.26))
                c.strokePath()
            }
        }

        let ink = rgb(0xffda85)
        if rows.isEmpty {
            label(
                cue.text, panel.insetBy(dx: pitch * 0.32, dy: 0), 0.72 * pitch, ink, "AvenirNext-Bold",
                align: .center, scale: true)
        } else {
            let elapsed = f.position + f.offset - cue.start
            let duration = min(0.32, max(0.015, (cue.end - cue.start) * 0.52))
            let phase = f.reduced ? 1 : max(0, min(1, elapsed / duration))
            var old = [[Character]]()
            if phase < 1, line.index > 0 {
                let previous = f.score.cues[line.index - 1]
                old = FlapBoard.rows(previous.text)
            }

            c.saveGState()
            c.translateBy(x: center.x, y: center.y)
            c.scaleBy(x: pitch / 100, y: pitch / 100)
            let face = font(110, "Menlo-Bold")
            let attrs: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: ink]
            func letter(_ value: String) {
                guard !value.isEmpty && value != " " else { return }
                let size = (value as NSString).size(withAttributes: attrs)
                (value as NSString).draw(
                    at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attrs)
            }
            let tile = CGRect(x: -47, y: -70, width: 94, height: 140)
            let upper = CGRect(x: -47, y: 0, width: 94, height: 70)
            let lower = CGRect(x: -47, y: -70, width: 94, height: 70)
            let charcoal = rgb(0x303238).cgColor
            let graphite = rgb(0x222429).cgColor
            let hinge = rgb(0x09090b).cgColor
            let metal = rgb(0x77787a).cgColor
            let shape = CGPath(roundedRect: tile, cornerWidth: 5, cornerHeight: 5, transform: nil)
            for row in rows.indices {
                for col in 0..<columns {
                    let value = FlapBoard.cell(rows, row: row, column: col, width: columns)
                    let oldValue = FlapBoard.cell(old, row: row, column: col, width: columns)
                    let delay = 0.28 * Double(row * columns + col) / Double(rowCount * columns)
                    let flip = max(0, min(1, (phase - delay) / 0.72))
                    c.saveGState()
                    c.translateBy(
                        x: 100 * (Double(col) - Double(columns - 1) / 2),
                        y: 147 * (Double(rowCount - 1) / 2 - Double(row)))
                    c.addPath(shape)
                    c.clip()
                    c.setFillColor(charcoal)
                    c.fill(upper)
                    c.setFillColor(graphite)
                    c.fill(lower)
                    if flip == 1 || value == oldValue {
                        letter(value)
                    } else {
                        // A leaf rotates about the middle seam: previous upper
                        // face folds down, then the next lower face unfolds.
                        c.saveGState()
                        c.clip(to: upper)
                        letter(value)
                        c.restoreGState()
                        c.saveGState()
                        c.clip(to: lower)
                        letter(oldValue)
                        c.restoreGState()
                        let foreshortening = cos(flip * .pi)
                        if abs(foreshortening) > 0.02 {
                            let top = foreshortening > 0
                            let half = top ? upper : lower
                            c.saveGState()
                            c.scaleBy(x: 1, y: abs(foreshortening))
                            c.clip(to: half)
                            c.setFillColor(top ? charcoal : graphite)
                            c.fill(half)
                            letter(top ? oldValue : value)
                            c.setFillColor(
                                Color.black.withAlphaComponent(0.60 * (1 - abs(foreshortening))).cgColor)
                            c.fill(half)
                            c.restoreGState()
                        }
                    }
                    c.setFillColor(hinge)
                    c.fill(CGRect(x: -47, y: -1.6, width: 94, height: 3.2))
                    c.setFillColor(metal)
                    for edge in [-47.0, 42.0] { c.fill(CGRect(x: edge, y: -4, width: 5, height: 8)) }
                    c.restoreGState()
                }
            }
            c.restoreGState()
        }
        if caption {
            label(
                cue.line, CGRect(x: area.minX, y: panel.minY - 39 * scale, width: area.width, height: 0),
                24 * scale, Color.white.withAlphaComponent(0.78), "AvenirNext-Medium", align: .center,
                scale: true)
        }
    }
}

private enum Turntable {
    // Keep groove drawing and text shaping out of the per-frame path. The
    // light reflection stays fixed while the record label turns beneath it.
    static let surface = bitmap(840, 840) { c in
        c.translateBy(x: 420, y: 420)
        let disc = CGRect(x: -419, y: -419, width: 838, height: 838)
        c.addEllipse(in: disc)
        c.clip()
        let ink = rgb(0x0c0c10)
        let light = rgb(0x454650)
        let shine = gradient(
            [ink, ink, light, ink, ink, light, ink, ink], [0, 0.17, 0.26, 0.36, 0.60, 0.74, 0.83, 1])
        c.drawLinearGradient(
            shine, start: CGPoint(x: -380, y: -180), end: CGPoint(x: 380, y: 180), options: [])
        for i in stride(from: 126, through: 406, by: 5) {
            let r = CGFloat(i)
            c.setLineWidth(i % 7 == 0 ? 2.9 : 1.5)
            c.setStrokeColor(Color.black.withAlphaComponent(0.56).cgColor)
            c.strokeEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
            c.setLineWidth(0.85)
            c.setStrokeColor(Color.white.withAlphaComponent(0.14).cgColor)
            c.strokeEllipse(in: CGRect(x: 1 - r, y: 1 - r, width: r * 2 - 2, height: r * 2 - 2))
        }
        c.setLineWidth(3)
        c.setStrokeColor(rgb(0x60616d).cgColor)
        c.strokeEllipse(in: disc.insetBy(dx: 3, dy: 3))
    }
    private static let artwork: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 3
        return cache
    }()

    static func inscription(_ phrase: String) -> CGImage {
        let key = phrase as NSString
        if let image = artwork.object(forKey: key) { return image }
        let image = bitmap(840, 840) { c in
            c.translateBy(x: 420, y: 420)
            let words = String(phrase.uppercased().prefix(52))
            let count = max(1, min(5, 35 / max(1, words.count + 3)))
            let text = String(repeating: words + "  •  ", count: count)
            let letters = Array(text)
            let step = 2 * Double.pi / Double(letters.count)
            let size = min(52, step * 370 * 1.18)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: size, weight: .bold),
                .foregroundColor: rgb(0xfff6de),
            ]
            for letter in letters {
                if letter != " " {
                    let glyph = String(letter) as NSString
                    let size = glyph.size(withAttributes: attrs)
                    glyph.draw(
                        at: CGPoint(x: -size.width / 2, y: 366 - size.height / 2), withAttributes: attrs)
                }
                c.rotate(by: -step)
            }
        }
        artwork.setObject(image, forKey: key)
        return image
    }
}

extension Stage {
    func vinyl(
        _ c: CGContext, _ f: Frame, _ line: Phrase, _ area: CGRect, scale: Double, overlay: Bool
    ) {
        let height = min(area.height, scale * 364)
        let r = min(height * 0.39, area.width * 0.36)
        guard r > 0 else { return }
        let center = CGPoint(x: area.midX - r * 0.06, y: area.midY + height * 0.095)
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.scaleBy(x: r / 140, y: r / 140)
        let disc = CGRect(x: -140, y: -140, width: 280, height: 280)
        c.setShadow(
            offset: CGSize(width: 0, height: -6), blur: 13,
            color: Color.black.withAlphaComponent(0.45).cgColor)
        c.draw(Turntable.surface, in: disc)
        c.setShadow(offset: .zero, blur: 0, color: nil)

        let spin = f.reduced ? 0 : -f.position * Double.pi / 7
        c.saveGState()
        c.rotate(by: spin)
        if f.showWordLine || line.current.lineOnly {
            c.draw(Turntable.inscription(line.current.line), in: disc)
        }
        let pressing = CGRect(x: -46, y: -46, width: 92, height: 92)
        c.setFillColor(sleeve.hot.cgColor)
        c.fillEllipse(in: pressing)
        c.addEllipse(in: pressing.insetBy(dx: 3, dy: 3))
        c.clip()
        if f.showArtwork {
            c.draw(sleeve.cover, in: pressing)
        } else {
            c.drawLinearGradient(
                gradient([sleeve.cool, sleeve.hot]), start: CGPoint(x: -36, y: -36),
                end: CGPoint(x: 36, y: 36), options: [])
        }
        c.restoreGState()

        func circle(_ x: Double, _ y: Double, _ radius: Double, _ tint: Color) {
            c.setFillColor(tint.cgColor)
            c.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        circle(0, 0, 5, rgb(0x121015))
        circle(0, 0, 3.1, rgb(0xe9e3d6))
        circle(-0.8, 0.9, 1.25, .white)
        // Move the pickup inward from the lead-in to the runout as playback
        // advances. The arm rotates about its pivot and stays rigid on seeks.
        let played = f.reduced ? 0.25 : min(1, max(0, f.position / max(1, f.track.duration)))
        c.translateBy(x: 144, y: 105)
        c.rotate(by: -0.39 * played)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for (width, tint) in [(8.0, 0x17171c), (5.0, 0xa8a7ad), (1.9, 0xecebed)] {
            c.setStrokeColor(rgb(tint).cgColor)
            c.setLineWidth(width)
            c.move(to: CGPoint(x: 3, y: 12))
            c.addLine(to: CGPoint(x: -14, y: -89))
            c.addLine(to: CGPoint(x: -35, y: -111))
            c.strokePath()
        }
        circle(0, 0, 15, rgb(0x101014))
        circle(0, 0, 13, rgb(0xb6b6bb))
        circle(0, 0, 10, rgb(0x36363c))
        circle(0, 0, 4, rgb(0xdadadf))
        c.translateBy(x: -36, y: -113)
        c.rotate(by: -Double.pi / 4)
        c.setFillColor(rgb(0x131316).cgColor)
        c.fill(CGRect(x: -7, y: -11, width: 14, height: 22))
        c.setFillColor(sleeve.hot.cgColor)
        c.fill(CGRect(x: -7, y: -11, width: 14, height: 6))
        c.restoreGState()

        // The fixed baseline keeps the lyric readable while its inscription
        // turns. A line-only source is always presented as a whole phrase.
        let advance = f.reduced ? 1 : line.wordArrival
        let y = area.minY + height * 0.096 - 8 * scale * (1 - advance)
        let box = CGRect(x: area.minX, y: y, width: area.width, height: 0)
        label(
            line.current.text, box, (line.current.lineOnly ? 36 : 49) * scale,
            .white, "AvenirNext-Heavy", align: .center, scale: true)
    }
}
