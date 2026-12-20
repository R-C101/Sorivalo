import Cocoa

enum WordMotion: String, CaseIterable {
    case shuffle = "Shuffle"
    case lift = "Lift"
    case drag = "Drag"
    case split = "Split"
    case pop = "Pop"
}

/// Plan once per score. Normalized coordinates let a seek, resize or redraw
/// recover exactly the same word and exit without retaining animation timers.
struct WordStep: Equatable {
    let point: CGPoint
    let motion: WordMotion

    static func plan(_ cues: [Cue]) -> [WordStep] {
        let choices = WordMotion.allCases.filter { $0 != .shuffle }
        var seed: UInt64 = 1
        for byte in (cues.first?.line ?? "").utf8.prefix(40) {
            seed = seed &* 31 &+ UInt64(byte)
        }
        func roll() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 32) / 4_294_967_296
        }
        var angle = roll() * 2 * .pi
        var point = CGPoint.zero
        var choice = 0
        return cues.indices.map { i in
            choice = (choice + 1 + Int(roll() * Double(choices.count - 1))) % choices.count
            if i > 0 {
                let gap = cues[i].start - cues[i - 1].start
                let stride = min(0.72, max(0.08, gap * 1.65))
                angle += (roll() - 0.5) * 2.5
                // Turn at the edges. Each hop is bounded even across verses.
                if abs(point.x + cos(angle) * stride) > 1 { angle = .pi - angle }
                if abs(point.y + sin(angle) * stride) > 1 { angle = -angle }
                point.x += cos(angle) * stride
                point.y += sin(angle) * stride
            }
            return WordStep(point: point, motion: choices[choice])
        }
    }

    func center(in area: CGRect, scale: CGFloat, drift: Bool) -> CGPoint {
        var result = CGPoint(x: area.midX, y: area.midY)
        guard drift else { return result }
        // Gradually open up space in larger windows. Cap travel on ultrawide displays.
        let room = min(1, max(0, min((area.width - 380) / 220, (area.height - 200) / 85)))
        result.x += point.x * min(0.215 * area.width, 154 * scale) * room
        result.y += point.y * area.height * 0.27 * room
        return result
    }

    static func progress(_ cues: [Cue], index: Int, time: Double, reduced: Bool) -> Double {
        if reduced { return 1 }
        let start = cues[index].start
        let gap = index + 1 < cues.count ? cues[index + 1].start - start : 1
        // Fast syllables get the majority of their interval at rest. At
        // display rates below 60 fps an extra-short transition just cuts.
        let duration = min(0.235, gap * 0.42)
        if duration < 0.055 { return 1 }
        let phase = min(1, max(0, (time - start) / duration))
        return 1 - pow(1 - phase, 2.5)
    }
}

extension Stage {
    func movingWords(
        _ c: CGContext, _ f: Frame, _ line: Phrase, _ area: CGRect, scale: CGFloat, overlay: Bool
    ) {
        let cues = f.score.cues
        let steps = f.score.wordSteps
        let i = line.index
        let caption = f.showWordLine && !overlay
        let drift = f.lyrics == .drift && !overlay && !f.reduced
        let captionY = drift ? area.minY + 26 * scale : area.midY - 82 * scale
        var field = area
        if overlay {
            field.size.height = 116 * scale
        } else if caption {
            let margin = drift ? 62.0 : 54.0
            field.origin.y += margin * scale
            field.size.height -= margin * scale
        }
        let size = (drift ? 106 : 124) * scale
        let t = WordStep.progress(cues, index: i, time: f.position + f.offset, reduced: f.reduced)
        let motion = f.wordMotion == .shuffle ? steps[i].motion : f.wordMotion
        let center = steps[i].center(in: field, scale: scale, drift: drift)
        let face = "AvenirNext-Heavy"
        let remaining = 1 - t
        let replace = i > 0 && !cues[i - 1].lineOnly && t < 1
        let previous = replace ? steps[i - 1].center(in: field, scale: scale, drift: drift) : center
        // Keep the width reserved for each word constant during the handoff,
        // otherwise long words change font size every time their origin moves.
        func available(_ point: CGPoint) -> Double { area.width - 2 * abs(point.x - area.midX) }
        let anchor = CGPoint(
            x: previous.x + (center.x - previous.x) * t,
            y: previous.y + (center.y - previous.y) * t)
        let height = size * 1.18
        let slot = CGRect(x: area.minX - anchor.x, y: -height / 2, width: area.width, height: height)
        c.saveGState()
        c.translateBy(x: anchor.x, y: anchor.y)
        func layer(
            _ index: Int, x: Double = 0, y: Double = 0, sx: Double = 1, sy: Double = 1,
            clip: CGRect? = nil
        ) {
            guard sx > 0.005, sy > 0.005 else { return }
            let width = available(index == i ? center : previous)
            c.saveGState()
            if let clip { c.clip(to: clip) }
            c.translateBy(x: x, y: y)
            c.scaleBy(x: sx, y: sy)
            label(
                cues[index].text, CGRect(x: -width / 2, y: 0, width: width, height: 0),
                size, .white, face, align: .center, scale: true)
            c.restoreGState()
        }
        if t == 1 {
            layer(i)
        } else if !replace {
            let k = 0.79 + 0.21 * t + 0.05 * sin(.pi * t)
            layer(i, sx: k, sy: k)
        } else if t == 0 {
            layer(i - 1)
        } else {
            c.clip(to: slot)
            switch motion {
            case .lift:
                layer(i - 1, y: height * t)
                layer(i, y: -height * remaining)
            case .drag:
                // Drag both words as one strip through a window fitted to
                // their widths. Only the two ends of the strip get clipped.
                let attributes: [NSAttributedString.Key: Any] = [.font: font(size, face)]
                let oldWidth = min(
                    available(previous), (cues[i - 1].text as NSString).size(withAttributes: attributes).width)
                let newWidth = min(
                    available(center), (cues[i].text as NSString).size(withAttributes: attributes).width)
                let span = oldWidth * remaining + newWidth * t + size * 0.12
                c.clip(to: CGRect(x: -span / 2, y: slot.minY, width: span, height: height))
                let direction = drift && center.x < previous.x ? -1.0 : 1.0
                let distance = direction * ((oldWidth + newWidth) / 2 + 0.18 * size)
                layer(i - 1, x: -distance * t)
                layer(i, x: distance * remaining)
            case .split:
                let gap = height * 0.5 * t
                layer(i - 1, y: gap, clip: slot.offsetBy(dx: 0, dy: gap + height / 2))
                layer(i - 1, y: -gap, clip: slot.offsetBy(dx: 0, dy: -gap - height / 2))
                layer(i, sx: 0.86 + 0.14 * t, clip: slot.insetBy(dx: 0, dy: height * remaining / 2))
            case .pop, .shuffle:
                let k = t + 0.18 * sin(.pi * t)
                layer(i - 1, y: size * 0.58 * t, sx: remaining, sy: remaining * remaining)
                layer(i, y: -size * 0.53 * remaining, sx: k, sy: t)
            }
        }
        c.restoreGState()
        if caption {
            label(
                line.current.line, CGRect(x: area.minX, y: captionY, width: area.width, height: 0),
                26 * scale, Color.white.withAlphaComponent(0.73), "AvenirNext-Medium",
                align: .center, scale: true)
        }
    }
}
