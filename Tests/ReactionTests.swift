import Cocoa

func runReactionTests() {
    let tuning = Reactivity()
    // Two seconds of sustained bass with a quiet high hat and a midrange
    // snare. These accents land inside the former bass-only refractory period.
    for rate in [44100, 48000, 96000] {
        var detector = RhythmDetector(rate: Double(rate))
        var kicks = 0
        var hats = 0
        var snares = 0
        var rises = 0
        var lastPulse = 0.0
        let count = rate / 100
        for i in 0..<200 {
            let hat = i % 25 == 12
            let snare = i % 50 == 24
            let values: [Float] = (0..<count).map { n in
                let phase = 2 * Double.pi * Double(i * count + n) / Double(rate)
                var x = 0.15 * sin(60 * phase)
                if hat { x += 0.014 * sin(7300 * phase) }
                if snare { x += 0.028 * sin(1100 * phase) }
                return Float(x)
            }
            let now = Double(i + 1) * 0.01
            let before = detector.rhythm
            values.withUnsafeBufferPointer { detector.feed($0, endingAt: now, tuning: tuning) }
            let r = detector.rhythm
            if r.bass.time > before.bass.time { kicks += 1 }
            if hat && r.high.time > before.high.time { hats += 1 }
            if snare && r.mid.time > before.mid.time { snares += 1 }
            let pulse = tuning.pulse(r.response(at: now, decay: 7.6))
            if (hat || snare) && pulse > lastPulse + 0.05 { rises += 1 }
            lastPulse = pulse
        }
        expect(
            kicks == 1 && hats == 8 && snares == 4, "detect soft hats and snares over held bass at \(rate) Hz")
        expect(rises == 12, "every soft accent changes the visible pulse at \(rate) Hz")
    }

    // Continuously changing midrange with no additional onset.
    var detector = RhythmDetector(rate: 48000)
    var low = 1.0
    var high = 0.0
    var attacks = 0
    for i in 0..<300 {
        let signal: [Float] = (0..<480).map { n in
            let t = Double(i * 480 + n) / 48000
            return Float((0.014 + 0.008 * cos(2 * .pi * t)) * sin(2 * .pi * 900 * t))
        }
        let t = Double(i + 1) * 0.01
        let before = detector.rhythm.mid.time
        signal.withUnsafeBufferPointer { detector.feed($0, endingAt: t, tuning: tuning) }
        if i > 100 {
            if detector.rhythm.mid.time > before { attacks += 1 }
            let pulse = tuning.pulse(detector.rhythm.response(at: t, decay: 7.6))
            low = min(low, pulse)
            high = max(high, pulse)
        }
    }
    expect(attacks == 0 && high - low > 0.12, "quiet passages drive continuous motion between attacks")
    expect(
        Reactivity(0).pulse(1) == 0 && tuning.pulse(0.4) > Reactivity(0.25).pulse(0.4)
            && Reactivity(1).pulse(0.4) > tuning.pulse(0.4), "sensitivity changes pulse amplitude")
    var f = Frame()
    let bands = Bands(repeating: 0.55)
    f.pulse = 0.1
    f.updateBands(bands, tuning: tuning)
    let quiet = f.bands
    f.pulse = 1
    f.updateBands(bands, tuning: tuning)
    expect(f.bands[0] > quiet[0] && f.bands.max() <= 1, "spectrum moves between FFT windows")
    f.updateBands(bands, tuning: Reactivity(0))
    expect(f.bands == .zero, "zero sensitivity suppresses audio motion")
    f.light = .steady
    let steady = f.edgeOpacity(overlay: false)
    f.pulse = 0
    expect(f.edgeOpacity(overlay: false) == steady, "steady lighting ignores the pulse")

    func cover(_ colors: [Int]) -> Sleeve {
        Sleeve(
            bitmap(48, 48) { c in
                for (i, color) in colors.enumerated() {
                    c.setFillColor(rgb(color).cgColor)
                    let w = 48 / colors.count
                    c.fill(CGRect(x: i * w, y: 0, width: w, height: 48))
                }
            })
    }
    var red = cover([0xe02020])
    var blue = cover([0x2030e0])
    expect(
        red.hot.redComponent > red.hot.blueComponent && blue.hot.redComponent < blue.hot.blueComponent,
        "album colors change when artwork changes")
    expect(red.cool.redComponent > red.cool.blueComponent, "single-hue art retains its hue")
    let many = cover([0xf02020, 0x10d010, 0x2222e0])
    expect(many.colors.tint(0.5).saturationComponent > 0.7, "bar gradient retains the third color")
    let grey = cover([0x0b0b0b, 0xcccccc])
    expect(
        grey.hot.saturationComponent < 0.03 && grey.cool.saturationComponent < 0.12, "neutral covers use silver"
    )
    red.scheme = .ocean
    blue.scheme = .ocean
    expect(red.hot == blue.hot && red.cool == blue.cool, "fixed palettes survive track changes")
}
