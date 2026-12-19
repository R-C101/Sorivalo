import Cocoa

enum Typography: String, CaseIterable {
    case words = "Words"
    case lines = "Lines"
    case messages = "Messages"
    case karaoke = "Karaoke"
    case stack = "Word stack"
    case type = "Typewriter"
    case echo = "Echo"
    case sky = "Constellation"
    case roll = "Lyric roll"
    case stamp = "Stamp"
    case curl = "Arc"
    case focus = "Spotlight"
    case departure = "Split flap"
    case vinyl = "Vinyl"
    case chimes = "Glass chimes"
    case off = "Off"
}

// The audio clock owns cue start/end times. A visual history can stay visible
// through a rest without keeping the previous word active in the beat detector.
extension Typography {
    func historyDuration(for cue: Cue) -> Double {
        switch self {
        case .messages: return 4
        case .lines, .roll, .stack, .type, .karaoke, .focus, .sky, .departure, .vinyl, .chimes: return 1.25
        default: return cue.lineOnly ? 1.25 : 0
        }
    }
}

extension Score {
    fileprivate func visibleIndex(at time: Double, style: Typography) -> Int? {
        guard let index = index(at: time) else { return nil }
        let cue = cues[index]
        return time < cue.end + style.historyDuration(for: cue) ? index : nil
    }
}

extension Frame {
    var visualCue: Cue? {
        guard let index = score.visibleIndex(at: position + offset, style: lyrics) else { return nil }
        return score.cues[index]
    }
}

// Derive all history from the current score. Seeking, reloading a song or
// switching modes can never preserve a bubble from a different timeline.
struct Phrase {
    let index: Int, first: Int, last: Int
    let current: Cue
    let progress: Double
    let isHeld: Bool
    let prefix: String, through: String
    let history: [Cue]
    let following: String
    let arrival: Double
    let wordArrival: Double

    init?(_ score: Score, _ time: Double, style: Typography = .words, reduced: Bool = false) {
        let all = score.cues
        guard let i = score.visibleIndex(at: time, style: style) else { return nil }
        let cue = all[i]
        index = i
        current = cue
        isHeld = time >= cue.end
        var start = i
        var end = i
        while start > 0 && all[start - 1].row == cue.row { start -= 1 }
        while end + 1 < all.count && all[end + 1].row == cue.row { end += 1 }
        first = start
        last = end
        let next = end + 1 < all.count ? all[end + 1] : nil
        if let next, next.start - all[end].end < 1.25 {
            following = next.line
        } else {
            following = ""
        }
        progress = min(1, max(0, (time - cue.start) / max(0.02, cue.end - cue.start)))

        // Settle before the next arrival even during fast passages. The row
        // transition keeps its own clock as words change within the same line.
        func advance(from start: Double, until next: Double?, duration: Double) -> Double {
            if reduced { return 1 }
            let span = min(duration, max(0.01, (next ?? (start + duration)) - start))
            let phase = min(1, max(0, (time - start) / span))
            return 1 - pow(1 - phase, 3)
        }
        arrival = advance(from: all[start].start, until: next?.start, duration: 0.32)
        wordArrival = advance(
            from: cue.start, until: i + 1 < all.count ? all[i + 1].start : nil, duration: 0.21)

        var cursor = cue.line.startIndex
        var before = ""
        var after = ""
        for word in all[start...i] {
            if let r = cue.line.range(of: word.text, range: cursor..<cue.line.endIndex) {
                before = String(cue.line[..<r.lowerBound])
                after = String(cue.line[..<r.upperBound])
                cursor = r.upperBound
            } else {
                before = after + " "
                after = before + word.text
            }
        }
        prefix = before
        through = i == end ? cue.line : after

        var past = [cue]
        var j = start - 1
        // One extra row holds the departing item until it reaches zero opacity.
        while j >= 0 && past.count < 5 {
            let old = all[j]
            guard all[j + 1].start - old.end < style.historyDuration(for: old) else { break }
            past.append(old)
            repeat { j -= 1 } while j >= 0 && all[j].row == old.row
        }
        history = past
    }

    // Leave reading time after the last keystroke, especially for short words.
    func typedText(reduced: Bool) -> String {
        if reduced || current.lineOnly || isHeld || progress >= 0.65 { return through }
        let letters = max(1, Int(ceil(Double(current.text.count) * progress / 0.65)))
        return prefix + current.text.prefix(letters)
    }

    struct Bubble {
        let text: String
        let entering: Bool
        let outgoing: Bool
        let offset: CGFloat
        let opacity: CGFloat
        let scale: CGFloat
    }

    func bubbles(overlay: Bool) -> [Bubble] {
        let capacity = overlay ? 3 : 4
        // Interpolate between the actual old and new stack origins. This keeps
        // every existing bubble at its exact previous coordinate at t = 0,
        // including the transition from a growing to a full stack.
        let prior = min(capacity, max(1, history.count - 1))
        let destination = min(capacity, history.count)
        let count = Double(prior) + Double(destination - prior) * arrival
        let origin = overlay ? 0 : -(count - 1) * 39
        return history.prefix(capacity + 1).enumerated().compactMap { j, old in
            let entering = j == 0
            let depth = Double(j) - (entering ? 0 : 1 - arrival)
            let entryOpacity = history.count == 1 ? 0.72 + 0.28 * arrival : arrival
            let visibility = j == capacity ? 1 - arrival : (entering ? entryOpacity : 1)
            guard visibility > 0 else { return nil }
            let lift = entering ? (history.count == 1 ? -14.0 : -78.0) * (1 - arrival) : 0
            return Bubble(
                text: entering ? through : old.line, entering: entering, outgoing: old.row % 2 == 0,
                offset: origin + depth * 78 + lift,
                opacity: (1 - 0.135 * depth) * visibility,
                scale: entering ? 0.72 + 0.28 * arrival : 1)
        }
    }
}

extension Stage {
    // A long lyric can exceed the width of a bubble even at the minimum font
    // size. Wrap it into two balanced rows, retaining the newest words at the end.
    private func drawMessage(_ text: String, width: Double, in box: CGRect, scale: Double) {
        let face = "AvenirNext-Medium"
        let ideal = 26 * scale
        if width <= box.width || (width * 15 / ideal < box.width - 2 && width <= box.width * 1.4) {
            label(text, box, ideal, .white, face, align: .center, scale: true)
            return
        }
        let words = text.split(whereSeparator: \.isWhitespace)
        let lines: [String]
        if words.count > 1 {
            let midpoint = text.count / 2
            var split = 1
            var length = words[0].count
            while split < words.count - 1 && length < midpoint {
                length += words[split].count + 1
                split += 1
            }
            lines = [words.prefix(split).joined(separator: " "), words.dropFirst(split).joined(separator: " ")]
        } else {
            lines = [text]
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingHead
        let size = max(11, 18 * scale)
        let point = lines.reduce(size) { point, part in
            let w = (part as NSString).size(withAttributes: [.font: font(size, face)]).width
            return min(point, max(11, size * box.width / max(1, w + 2)))
        }
        for (i, part) in lines.enumerated() {
            let string = NSAttributedString(
                string: part,
                attributes: [.font: font(point, face), .foregroundColor: Color.white, .paragraphStyle: style])
            let h = ceil(string.size().height)
            let center = lines.count == 1 ? box.midY : box.midY + (i == 0 ? 1 : -1) * h / 2
            string.draw(in: CGRect(x: box.minX, y: center - h / 2, width: box.width, height: h + 1))
        }
    }

    func lyrics(_ c: CGContext, _ f: Frame, _ area: CGRect, scale: Double, overlay: Bool) {
        c.saveGState()
        defer { c.restoreGState() }
        let width = area.width
        let s = scale * (overlay ? 0.58 : 1)
        let x = area.midX
        let y = overlay ? area.minY + 58 * s : area.midY
        let heavy = "AvenirNext-Heavy"
        let bold = "AvenirNext-Bold"
        let dim = Color.white.withAlphaComponent(0.73)
        if overlay { c.setShadow(offset: CGSize(width: 0, height: -2), blur: 7, color: Color.black.cgColor) }
        func center(
            _ text: String, _ dy: Double, _ size: Double, _ color: Color = .white,
            _ face: String = "AvenirNext-Heavy"
        ) {
            label(
                text, CGRect(x: area.minX, y: y + dy * s, width: width, height: 0), size * s, color, face,
                align: .center, scale: true)
        }
        if f.lyrics == .off && f.track.duration > 0 { return }
        if !f.message.isEmpty {
            center(f.message, 0, 42, .white, bold)
            return
        }
        if f.lyrics == .off { return }
        let time = f.position + f.offset
        guard let line = Phrase(f.score, time, style: f.lyrics, reduced: f.reduced) else { return }
        let cue = line.current
        let text = cue.line
        let duration = min(0.26, 0.66 * max(0.06, cue.end - cue.start))
        let phase = f.reduced ? 1 : min(1, max(0, (time - cue.start) / duration))
        let entry = f.reduced ? 0 : pow(1 - phase, 3)
        let release = f.reduced ? 0 : pow(max(0, 1 - max(0, cue.end - time) / min(0.09, duration)), 2)
        let slide = 1 - line.arrival
        let progress = f.reduced || cue.lineOnly || line.isHeld ? 1 : line.progress
        let rowPhase = line.history.count > 1 ? line.arrival : 1
        let slidingLine = f.lyrics == .karaoke || f.lyrics == .focus
        // Keep the old phrase visible while its preview rises to the active row.
        // Do this with y positions, so the sweep itself stays on the music clock.
        if slidingLine && rowPhase < 1 {
            let previous = line.history[1].line
            let alpha = 1 - rowPhase
            center(previous, 54 * rowPhase, 50, Color.white.withAlphaComponent(alpha), bold)
            c.setAlpha(overlay ? rowPhase : 0.73 + 0.27 * rowPhase)
            c.translateBy(x: 0, y: -(overlay ? 28 : 74) * alpha * s)
        }
        func measure(_ str: String, _ face: NSFont) -> Double {
            (str as NSString).size(withAttributes: [.font: face]).width
        }
        if cue.lineOnly {
            switch f.lyrics {
            case .words, .karaoke, .focus, .curl:
                center(text, 0, 50, .white, bold)
                if !overlay { center(line.following, -80, 24, dim, "AvenirNext-Medium") }
                return
            default: break
            }
        }
        switch f.lyrics {
        case .words, .stamp, .echo:
            let primary = overlay || cue.lineOnly ? 0.0 : 27.0
            let stamp = f.lyrics == .stamp
            if f.lyrics == .echo {
                for j in (1...4).reversed() {
                    let u = Double(j)
                    let color = j % 2 == 0 ? sleeve.cool : sleeve.hot
                    center(
                        cue.text, primary + u * (9 + entry * 18), 114, color.withAlphaComponent((5 - u) * 0.10))
                }
            }
            c.saveGState()
            c.translateBy(x: x, y: y + primary * s)
            if stamp {
                c.rotate(by: (line.index % 2 == 0 ? -1 : 1) * (0.06 + 0.15 * entry))
                let box = CGRect(x: -width * 0.47, y: -56 * s, width: width * 0.94, height: 112 * s)
                c.setFillColor((line.index % 2 == 0 ? sleeve.cool : sleeve.hot).cgColor)
                c.addPath(CGPath(roundedRect: box, cornerWidth: 11 * s, cornerHeight: 11 * s, transform: nil))
                c.fillPath()
                label(
                    cue.text.uppercased(), box.insetBy(dx: 14 * s, dy: 0), 89 * s, rgb(0x100919), heavy,
                    align: .center, scale: true)
            } else {
                let k = 1 - 0.11 * entry + 0.013 * sin(phase * Double.pi) - 0.013 * release
                c.scaleBy(x: k, y: k)
                label(
                    cue.text,
                    CGRect(x: -width / 2, y: (-21 * entry + 7 * release) * s, width: width, height: 0),
                    (f.lyrics == .echo ? 114 : 124) * s, .white, heavy, align: .center, scale: true)
            }
            c.restoreGState()
            if !overlay && !cue.lineOnly { center(text, -82, 26, dim, "AvenirNext-Medium") }
        case .lines:
            if rowPhase < 1 {
                center(
                    line.history[1].line, 74 * rowPhase, 52, Color.white.withAlphaComponent(1 - rowPhase), bold)
                center(text, -74 * slide, 52, Color.white.withAlphaComponent(rowPhase), bold)
            } else {
                center(text, -14 * slide, 52, .white, bold)
            }
        case .messages:
            let face = font(26 * s, "AvenirNext-Medium")
            for bubble in line.bubbles(overlay: overlay) {
                let targetWidth = measure(bubble.text, face)
                let growing = bubble.entering && !cue.lineOnly && !line.isHeld
                let growth = growing ? max(0, targetWidth - measure(line.prefix, face)) * entry * 0.45 : 0
                let bubbleWidth = min(width * 0.94, max(65 * s, targetWidth + 46 * s - growth))
                let box = CGRect(x: 0, y: -30 * s, width: bubbleWidth, height: 60 * s)
                c.saveGState()
                // Anchor the entrance to the outside edge like an incoming or
                // outgoing message. Older bubbles move independently above it.
                c.translateBy(
                    x: bubble.outgoing ? area.maxX - 5 * s : area.minX + 5 * s, y: y + bubble.offset * s)
                c.scaleBy(x: bubble.scale, y: bubble.scale)
                if bubble.outgoing { c.translateBy(x: -bubbleWidth, y: 0) }
                c.setAlpha(bubble.opacity)
                c.setFillColor((bubble.outgoing ? rgb(0x0877eb) : rgb(0x39373f)).cgColor)
                c.addPath(CGPath(roundedRect: box, cornerWidth: 28 * s, cornerHeight: 28 * s, transform: nil))
                c.fillPath()
                c.saveGState()
                c.translateBy(x: bubble.outgoing ? box.maxX : box.minX, y: box.minY)
                c.scaleBy(x: bubble.outgoing ? s : -s, y: s)
                c.move(to: CGPoint(x: -19, y: 6))
                c.addQuadCurve(to: CGPoint(x: 5, y: 0), control: CGPoint(x: -6, y: -1))
                c.addQuadCurve(to: CGPoint(x: -1, y: 23), control: CGPoint(x: -1, y: 7))
                c.fillPath()
                c.restoreGState()
                drawMessage(bubble.text, width: targetWidth, in: box.insetBy(dx: 16 * s, dy: 0), scale: s)
                c.restoreGState()
            }
        case .type:
            func typeRow(_ phrase: String, shown: String, dy: Double, alpha: Double, cursor: Bool) {
                let face = "Menlo-Bold"
                let ideal = 41 * s
                let size = max(
                    12, min(ideal, ideal * (width - 10) / max(1, measure(phrase, font(ideal, face)))))
                let typeface = font(size, face)
                let left = x - min(width - 10, measure(phrase, typeface)) / 2
                let clipped = measure(shown, typeface) > width - 12
                let display = clipped ? String(shown.suffix(max(1, Int(width / size / 0.64) - 1))) : shown
                let ox = clipped ? area.minX : left
                let baseline = y + dy * s
                c.saveGState()
                defer { c.restoreGState() }
                c.setAlpha(alpha)
                label(display, CGRect(x: ox, y: baseline, width: width, height: 0), size, .white, face)
                if cursor {
                    c.setFillColor(sleeve.hot.cgColor)
                    c.fill(
                        CGRect(
                            x: ox + measure(display, typeface) + 2, y: baseline - size * 0.55, width: 3,
                            height: size * 1.1))
                }
            }
            if rowPhase < 1 {
                let completed = line.history[1].line
                typeRow(completed, shown: completed, dy: 64 * rowPhase, alpha: 1 - rowPhase, cursor: false)
            }
            typeRow(
                text, shown: line.typedText(reduced: f.reduced), dy: -64 * (1 - rowPhase), alpha: rowPhase,
                cursor: true)
        case .karaoke, .focus:
            let face = bold
            let intended = 56 * s
            let size = max(
                12, min(intended, intended * (width - 10) / max(1, measure(text, font(intended, face)))))
            let typeface = font(size, face)
            let left = x - min(width - 10, measure(text, typeface)) / 2
            let start = left + measure(line.prefix, typeface)
            let end = left + measure(line.through, typeface)
            if f.lyrics == .focus && !line.isHeld {
                c.setFillColor(sleeve.cool.withAlphaComponent(0.54).cgColor)
                let box = CGRect(
                    x: start - 4, y: y - size * 0.65, width: max(4, end - start + 8), height: size * 1.3)
                c.addPath(CGPath(roundedRect: box, cornerWidth: 6, cornerHeight: 6, transform: nil))
                c.fillPath()
            }
            center(text, 0, size / s, Color.white.withAlphaComponent(0.48), face)
            c.saveGState()
            let x0 = f.lyrics == .focus && !line.isHeld ? start - 2 : area.minX
            let x1 = f.lyrics == .focus ? (line.isHeld ? x0 : end + 2) : start + (end - start) * progress
            c.clip(to: CGRect(x: x0, y: y - size, width: max(0, x1 - x0), height: size * 2))
            center(text, 0, size / s, .white, face)
            c.restoreGState()
            if !overlay { center(line.following, -74, 23, dim, "AvenirNext-Medium") }
        case .stack:
            let all = f.score.cues
            var oldest = line.index
            while oldest > 0 && oldest > line.index - 4 {
                let previous = all[oldest - 1]
                guard all[oldest].start - previous.end < f.lyrics.historyDuration(for: previous) else { break }
                oldest -= 1
            }
            let advance = oldest == line.index ? 1 : line.wordArrival
            for index in oldest...line.index {
                let j = line.index - index
                let depth = Double(j) - (1 - advance)
                let dy = (overlay ? 0.0 : -87.0) + depth * 71
                let fade = j == 0 ? advance : (j == 4 ? 1 - advance : 1)
                let opacity = (1 - 0.24 * max(0, depth)) * fade
                guard opacity > 0 else { continue }
                let size = 47 + 38 * max(0, 1 - abs(depth))
                center(all[index].text, dy, size, Color.white.withAlphaComponent(opacity))
            }
        case .roll:
            let incoming = line.history.count > 1 ? line.arrival : 1
            let remaining = 1 - incoming
            let dy = -77 * remaining
            if line.history.count > 2 && remaining > 0 {
                center(
                    line.history[2].line, 77 + 77 * incoming, 29, dim.withAlphaComponent(0.73 * remaining),
                    bold)
            }
            if line.history.count > 1 {
                let oldColor = Color.white.withAlphaComponent(1 - 0.27 * incoming)
                center(line.history[1].line, dy + 77, 29 + 23 * remaining, oldColor, bold)
            }
            let opacity = overlay ? incoming : 0.73 + 0.27 * incoming
            center(text, dy, 29 + 23 * incoming, Color.white.withAlphaComponent(opacity), bold)
            if !overlay { center(line.following, dy - 77, 29, dim.withAlphaComponent(0.73 * incoming), bold) }
        case .departure: departure(c, f, line, area, scale: s, overlay: overlay)
        case .chimes: chimes(c, f, line, area, scale: s, overlay: overlay)
        case .vinyl: vinyl(c, f, line, area, scale: s, overlay: overlay)
        case .sky:
            drawConstellation(c, frame: f, phrase: line, in: area, overlay: overlay)
        case .curl:
            guard cue.text.count <= 17 else {
                center(cue.text, 0, 65)
                return
            }
            let letters = Array(cue.text)
            let angle = min(1.65, Double(letters.count) * 0.19)
            let radius = min(width * 0.53, 283 * s)
            let size = min(80 * s, 1.35 * radius * angle / Double(max(1, letters.count)))
            for (i, letter) in letters.enumerated() {
                let theta = angle * ((Double(i) + 0.5) / Double(letters.count) - 0.5)
                c.saveGState()
                c.translateBy(
                    x: x + sin(theta) * radius,
                    y: y + (cos(theta) - 1) * radius + (overlay ? 94 : 32) * s - entry * 24 * s)
                c.rotate(by: -theta)
                label(
                    String(letter), CGRect(x: -size, y: 0, width: 2 * size, height: 0), size, .white, heavy,
                    align: .center)
                c.restoreGState()
            }
            if !overlay { center(text, -108, 24, dim) }
        case .off: break
        }
    }
}
