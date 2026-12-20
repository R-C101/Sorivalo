import Cocoa

private func testMusicClock() {
    var clock = PlaybackClock()
    // A track can be stuck loading while Music keeps returning "playing".
    // Check between polls as well as at them to catch a sawtooth playhead.
    var stable = true
    for i in 0..<10 {
        let t = Double(i) * 0.45
        clock.syncMusic(i % 2 == 0 ? 0 : 0.02, at: t, running: true, reset: i == 0)
        stable = stable && clock.playing && !clock.advancing(at: t) && clock.value(t + 0.44) == 0
    }
    expect(stable, "Music loading holds the first lyric and suppresses repeated pulses")
    clock.syncMusic(0, at: 4.5, running: false, reset: false)
    clock.toggle(at: 5)
    expect(clock.playing && clock.value(5.25) == 0, "Play at zero waits for Music to advance")
    clock.syncMusic(0, at: 5.3, running: true, reset: false)
    clock.syncMusic(0.25, at: 5.75, running: true, reset: false)
    expect(clock.advancing(at: 6) && clock.value(6) == 0.5, "first advancing poll starts interpolation")

    clock.syncMusic(65, at: 6.2, running: false, reset: false)
    clock.toggle(at: 7)
    clock.syncMusic(65, at: 7.02, running: true, reset: false)
    expect(clock.advancing(at: 7.2) && clock.value(7.2) > 65.15, "immediate play confirmation keeps moving")
    clock.syncMusic(65.5, at: 7.5, running: true, reset: false)
    let frozen = clock.value(7.95)
    clock.syncMusic(65.5, at: 7.95, running: true, reset: false)
    clock.syncMusic(65.62, at: 8.4, running: true, reset: false)
    expect(clock.value(8.8) == frozen, "mid-song stall holds the displayed word through catch-up")
    clock.syncMusic(66.07, at: 8.85, running: true, reset: false)
    expect(clock.advancing(at: 9) && clock.value(9) > 66.2, "resume after a mid-song stall")
    expect(
        clock.advancing(at: 10.6) && !clock.advancing(at: 11) && clock.value(11) == clock.value(80),
        "bridge one failed Music read and cap stale extrapolation")
    clock.syncMusic(12, at: 11.5, running: true, reset: false)
    expect(clock.value(11.75) == 12.25, "backward Music seek resets the playhead")
    clock.syncMusic(0, at: 12, running: true, reset: false)
    expect(clock.value(12.4) == 0, "seek to start waits for real progress")
    clock.syncMusic(32, at: 12.45, running: true, reset: true)
    expect(clock.value(12.7) == 32.25, "a new song clears Music loading state")
    clock.set(0, at: 13, running: true, reset: true)
    expect(clock.value(30) == 17, "switching to preview removes Music extrapolation limits")
}

func runReactionTests() {
    testMusicClock()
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
