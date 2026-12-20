import Foundation

enum LaunchStyle: String, CaseIterable {
    case sound = "Title and sound"
    case silent = "Title only"
    case off = "Off"
}

/// Both the build-time synthesizer and title animation use this score.
enum LaunchCue {
    static let duration = 1.55
    static let impact = 0.105
    static let answer = 0.435

    static func envelope(_ time: Double, onset: Double, decay: Double) -> Double {
        let t = max(0, time - onset)
        return (1 - exp(-t * 150)) * exp(-decay * t)
    }

    static func bass(_ time: Double) -> Double { envelope(time, onset: impact, decay: 4.8) }
    static func shimmer(_ time: Double) -> Double { envelope(time, onset: answer, decay: 3.7) }

    // A falling sine kick lands on D2. Quiet overtones carry the fundamental
    // on laptop speakers, followed by an A and E with a soft glassy attack.
    static func sample(_ time: Double) -> Double {
        let tau = Double.pi * 2
        let t = time - impact
        let phase = tau * (73.416 * t + 2.4 * (1 - exp(-32 * max(0, t))))
        let body = sin(phase) + 0.42 * sin(phase * 2) + 0.16 * sin(phase * 3)
        let bell = tau * 440 * (time - answer)
        let air = sin(bell) + 0.46 * sin(bell * 1.4983) + 0.12 * sin(bell * 3.007)
        let tail = min(1, max(0, (duration - time) / 0.17))
        return tail
            * (0.34 * bass(time) * body + 0.075 * shimmer(time) * air
                + 0.06 * envelope(time, onset: impact + 0.04, decay: 3.4) * sin(tau * 293.665 * t))
    }

    /// Write a short mono PCM resource during packaging. No synthesizer,
    /// microphone, or live analysis graph runs at launch.
    static func wave() -> Data {
        let rate = 44100
        let frames = Int(duration * Double(rate))
        var data = Data()
        func tag(_ text: String) { data.append(contentsOf: text.utf8) }
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) }
        }
        tag("RIFF")
        number(UInt32(36 + frames * 2))
        tag("WAVEfmt ")
        number(UInt32(16))
        number(UInt16(1))
        number(UInt16(1))
        number(UInt32(rate))
        number(UInt32(rate * 2))
        number(UInt16(2))
        number(UInt16(16))
        tag("data")
        number(UInt32(frames * 2))
        for i in 0..<frames {
            number(Int16(sample(Double(i) / Double(rate)) * 32767))
        }
        return data
    }
}
