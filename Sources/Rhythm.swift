import Foundation

/// One control for the loudness gate, onset contrast and visual range.
/// A higher setting picks up smaller changes as well as drawing larger hits.
struct Reactivity {
    static let defaultSensitivity = 0.70
    let sensitivity: Double
    init(_ sensitivity: Double = Self.defaultSensitivity) {
        self.sensitivity = max(0, min(1, sensitivity))
    }

    var floor: Double { 0.00065 + 0.009 * (1 - sensitivity) * (1 - sensitivity) }
    var contrast: Double { 1.86 - 0.64 * sensitivity }

    func pulse(_ raw: Double) -> Double {
        let gain = 1.55 * sensitivity
        let v = max(0, min(1, raw))
        // Boost soft hits without flattening the top of the envelope.
        return gain <= 1 ? gain * v : v + (gain - 1) * v * (1 - v) * 1.6
    }

    /// Preserve differences between frequency bins even near the top of the
    /// display. Let attacks move the bars between consecutive FFT updates.
    func bandGain(pulse: Double) -> Float {
        Float(sensitivity * (1.28 + 0.96 * pulse))
    }
}

/// Keep attacks separate so a quieter hat can't cancel a kick that just landed.
struct Rhythm {
    struct Accent {
        var time = -100.0
        var strength = 0.0

        func envelope(at time: Double, decay: Double) -> Double {
            let age = max(0, time - self.time - 0.024)
            return age * decay < 8 ? strength * exp(-age * decay) : 0
        }
    }

    var bass = Accent(), mid = Accent(), high = Accent()
    var body = 0.0

    func response(at time: Double, decay: Double) -> Double {
        let kick = bass.envelope(at: time, decay: decay)
        let middle = mid.envelope(at: time, decay: decay * 1.24)
        let top = high.envelope(at: time, decay: decay * 1.5)
        let attack = max(kick, middle, top)
        let overlap = min(1, kick + middle + top - attack)
        return attack + (1 - attack) * (body * 0.52 + overlap * 0.4)
    }
}

/// Runs on the utility worker only. Two cascaded low-pass filters for the
/// kick and two high-pass filters for each of the other bands avoid FFT work
/// in Pulse mode. Each band has its own moving reference and retrigger time.
struct RhythmDetector {
    private struct Lane {
        var average = 0.0, previous = 0.0, crest = 0.0
        var cooldown = 0

        mutating func update(
            _ rms: Double, at time: Double, tuning: Reactivity, gap: Int,
            weight: Double, accent: inout Rhythm.Accent
        ) -> Double {
            cooldown = max(0, cooldown - 1)
            crest = max(rms, crest * 0.968)
            let gate = max(tuning.floor, average * tuning.contrast, crest * 0.16)
            if cooldown == 0 && rms > gate && rms > previous * (1.30 - 0.23 * tuning.sensitivity) {
                let impact = min(1, sqrt(rms / 0.07))
                let contrast = min(1, (rms / gate - 1) * 0.7)
                accent = Rhythm.Accent(time: time, strength: weight * (0.37 + 0.38 * impact + 0.25 * contrast))
                cooldown = gap
            }
            if cooldown >= gap - 2 {
                average = max(average, rms * 0.94)
            }
            average += (rms - average) * 0.074
            previous = rms
            // Keep following dynamics even below the onset threshold. A
            // slowly falling local peak brings quiet passages into range.
            let level = max(0, rms - tuning.floor * 0.35) / max(0.007, crest)
            let lift = min(1, max(0, (rms - average * 0.75) / max(0.003, average * 0.65)))
            return level * (0.6 + 0.4 * lift) * weight
        }
    }

    private let lowAlpha: Double, midAlpha: Double, highAlpha: Double
    private let frames: Int, rate: Double
    private var low1 = 0.0, low2 = 0.0, mid1 = 0.0, mid2 = 0.0, high1 = 0.0, high2 = 0.0
    private var bass = Lane(), mid = Lane(), high = Lane()
    // A 10 ms slice of a sustained sub-bass note may contain only a
    // fraction of one cycle. Average adjacent windows before testing onsets.
    private var priorLow = 0.0, priorMid = 0.0
    private var count = 0
    private var lowPower = 0.0, midPower = 0.0, highPower = 0.0
    private(set) var rhythm = Rhythm()
    private(set) var lastSignal = -100.0

    init(rate: Double) {
        self.rate = rate
        frames = max(1, Int((rate / 100).rounded()))
        lowAlpha = 1 - exp(-2 * .pi * 155 / rate)
        midAlpha = 1 - exp(-2 * .pi * 380 / rate)
        highAlpha = 1 - exp(-2 * .pi * 3000 / rate)
    }

    mutating func feed(_ values: UnsafeBufferPointer<Float>, endingAt now: Double, tuning: Reactivity) {
        for (index, sample) in values.enumerated() {
            let x = Double(sample)
            low1 += lowAlpha * (x - low1)
            low2 += lowAlpha * (low1 - low2)
            mid1 += midAlpha * (x - mid1)
            mid2 += midAlpha * (x - mid1 - mid2)
            let upper = x - mid1 - mid2
            high1 += highAlpha * (upper - high1)
            high2 += highAlpha * (upper - high1 - high2)
            let treble = upper - high1 - high2
            lowPower += low2 * low2
            midPower += high1 * high1
            highPower += treble * treble
            count += 1
            if count < frames { continue }
            let t = now - Double(values.count - 1 - index) / rate
            let low = sqrt((lowPower + priorLow) / (2 * Double(count)))
            let middle = sqrt((midPower + priorMid) / (2 * Double(count)))
            priorLow = lowPower
            priorMid = midPower
            let top = sqrt(highPower / Double(count))
            if max(low, middle, top) > 0.00001 { lastSignal = t }
            let a = bass.update(low, at: t, tuning: tuning, gap: 12, weight: 1, accent: &rhythm.bass)
            let b = mid.update(middle, at: t, tuning: tuning, gap: 8, weight: 0.91, accent: &rhythm.mid)
            let c = high.update(top, at: t, tuning: tuning, gap: 6, weight: 0.84, accent: &rhythm.high)
            let body = min(1, 0.32 * (a + b + c) + 0.54 * max(a, b, c))
            rhythm.body += (body - rhythm.body) * (body > rhythm.body ? 0.6 : 0.18)
            count = 0
            lowPower = 0
            midPower = 0
            highPower = 0
        }
    }
}
