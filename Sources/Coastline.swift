import Cocoa

/// A ridge is a snapshot of the spectrum at an attack. History is measured
/// against the playhead, so it freezes on pause and travels with the window.
struct Coastline {
    struct Ridge {
        let time: Double
        let heights: [CGFloat]

        init(time: Double, bands: Bands, pulse: Double) {
            self.time = time
            let bass = Double((0..<7).map { bands[$0] }.max() ?? 0)
            let treble = Double((23..<32).map { bands[$0] }.max() ?? 0)
            var samples = [CGFloat]()
            samples.reserveCapacity(97)
            for i in 0...96 {
                let x = Double(i) / 96
                let u = x * 31
                let left = Int(u)
                let a = Double(bands[left])
                let b = Double(bands[min(31, left + 1)])
                let level = a + (b - a) * (u - Double(left))
                let peak = pow(max(0, sin(29 * x + 0.8 * time)), 4)
                let detail = treble * (0.5 + 0.5 * sin(147 * x + 3 * time))
                let body = 0.30 * bass + 0.50 * level + 0.20 * pulse
                samples.append(min(1, body * (0.27 + 0.63 * peak) + 0.10 * detail))
            }
            heights = samples
        }
    }

    private(set) var ridges = [Ridge]()
    private var previousTime: Double?
    private var previousPulse = 0.0

    mutating func record(time: Double, bands: Bands, pulse: Double) {
        if let previousTime {
            if time == previousTime { return }
            if time < previousTime - 0.08 || time - previousTime > 0.8 {
                ridges.removeAll(keepingCapacity: true)
            }
        }
        previousTime = time
        defer { previousPulse = pulse }
        while let first = ridges.first, time - first.time >= 8 { ridges.removeFirst() }
        let gap = time - (ridges.last?.time ?? -10)
        guard gap >= 0.48 || (gap >= 0.20 && pulse > previousPulse + 0.09) else { return }
        ridges.append(Ridge(time: time, bands: bands, pulse: pulse))
    }
}

extension Stage {
    func drawCoastline(_ c: CGContext, _ bounds: CGRect, _ frame: Frame, controls: Bool) {
        let width = bounds.width
        let depth = min(bounds.height * 0.16, width * 0.095)
        let palette = sleeve.colors
        c.setLineJoin(.round)
        c.setLineCap(.round)
        func trace(_ ridge: Coastline.Ridge, distance: Double) {
            let path = CGMutablePath()
            let baseline = 2 + depth * 0.52 * distance
            let height = depth * (0.78 - distance * 0.48)
            let shift = distance * width * 0.065
            for (index, value) in ridge.heights.enumerated() {
                let x = CGFloat(index) / CGFloat(ridge.heights.count - 1)
                let px = x * width * 1.07 - shift
                let fade = controls ? 0.34 + 0.66 * min(1, abs(px / width - 0.5) * 3) : 1
                let point = CGPoint(x: px, y: fade * (baseline + height * value))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            let strength = frame.brightness * (1 - distance)
            c.setAlpha(strength * 0.16)
            c.setLineWidth(max(2, depth * 0.048))
            c.setStrokeColor(palette.tint(min(1, distance * 1.4)).cgColor)
            c.addPath(path)
            c.strokePath()
            c.setAlpha(strength * (distance == 0 ? 1 : 0.78))
            c.setLineWidth(max(0.85, depth * (0.018 - distance * 0.009)))
            c.addPath(path)
            c.strokePath()
        }

        if frame.reduced {
            for n in (0...11).reversed() {
                let t = Double(n) / 12
                trace(.init(time: 8 * t, bands: Bands(repeating: 0.52), pulse: 0.24), distance: t)
            }
            return
        }
        for ridge in frame.coastline.ridges {
            let distance = min(1, max(0, (frame.position - ridge.time) / 8))
            if distance > 0.002 { trace(ridge, distance: distance) }
        }
        trace(.init(time: frame.position, bands: frame.bands, pulse: frame.pulse), distance: 0)
    }
}
