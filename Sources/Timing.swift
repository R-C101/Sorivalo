import Foundation

struct Cue: Equatable {
    let start: Double
    let end: Double
    let text: String
    let line: String
    let measured: Bool
    var row: Int = 0
    var lineOnly = false
    var lineEnd: Double? = nil
}

/// Immutable so timing classification is paid once, never in a frame callback.
struct Score {
    let cues: [Cue]
    let quality: String
    let hasEstimates: Bool
    let hasWordTiming: Bool
    var source: String
    let plain: String

    init(cues: [Cue] = [], source: String = "", plain: String = "") {
        self.cues = cues
        self.source = source
        self.plain = plain
        hasWordTiming = cues.contains(where: \.measured)
        hasEstimates = cues.contains { !$0.measured && !$0.lineOnly }
        if cues.isEmpty {
            quality = plain.isEmpty ? "No synced lyrics" : "Plain lyrics"
        } else if hasWordTiming {
            quality = cues.allSatisfy(\.measured) ? "Word timing" : "Mixed timing"
        } else {
            quality = hasEstimates ? "Estimated words" : "Line timing"
        }
    }

    /// Keep genuine word timestamps in mixed files. Never invent a position
    /// within an untimed line when word estimation is disabled.
    func lineSynced() -> Score {
        guard hasEstimates else { return self }
        var result: [Cue] = []
        for c in cues {
            if c.measured || c.lineOnly {
                result.append(c)
            } else if result.last?.row != c.row {
                result.append(
                    Cue(
                        start: c.start, end: c.lineEnd ?? c.end,
                        text: c.line, line: c.line, measured: false,
                        row: c.row, lineOnly: true))
            }
        }
        return Score(cues: result, source: source, plain: plain)
    }

    func cue(at time: Double) -> Cue? {
        guard let index = index(at: time), time < cues[index].end else { return nil }
        return cues[index]
    }

    func index(at time: Double) -> Int? {
        var lo = 0
        var hi = cues.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= time { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 ? lo - 1 : nil
    }

}

struct PlaybackClock {
    var position = 0.0, sampled = 0.0, playing = false
    func value(_ now: Double) -> Double { position + (playing ? max(0, now - sampled) : 0) }
    mutating func toggle(at time: Double) {
        set(value(time), at: time, running: !playing, reset: true)
    }
    mutating func set(_ seconds: Double, at now: Double, running: Bool, reset: Bool) {
        let error = seconds - value(now)
        position = reset || !running || !playing || abs(error) > 0.18 ? seconds : value(now) + 0.3 * error
        playing = running
        sampled = now
    }
}
