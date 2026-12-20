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
    static let cueLimit = 100_000
    let cues: [Cue]
    let wordSteps: [WordStep]
    let quality: String
    let hasEstimates: Bool
    let hasWordTiming: Bool
    var source: String
    let plain: String

    init(cues: [Cue] = [], source: String = "", plain: String = "") {
        self.cues = cues
        wordSteps = WordStep.plan(cues)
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
    private var musicPosition: Double?
    private var holding = false
    private static let seekTolerance = 0.1

    // A single failed read takes about 1.7s including the retry delay. Bridge
    // it, but never run through the song indefinitely on a stale Apple event.
    private var extrapolationLimit: Double { musicPosition == nil ? .infinity : 2 }

    func advancing(at now: Double) -> Bool {
        playing && !holding && now - sampled < extrapolationLimit
    }

    func value(_ now: Double) -> Double {
        guard playing && !holding else { return position }
        return position + min(extrapolationLimit, max(0, now - sampled))
    }

    mutating func toggle(at time: Double) {
        position = value(time)
        sampled = time
        playing.toggle()
        if playing, let musicPosition, musicPosition < Self.seekTolerance { holding = true }
    }

    mutating func set(_ seconds: Double, at now: Double, running: Bool, reset: Bool) {
        let error = seconds - value(now)
        position = reset || !running || !playing || abs(error) > 0.18 ? seconds : value(now) + 0.3 * error
        playing = running
        sampled = now
        holding = false
        musicPosition = nil
    }

    /// Music reports "playing" while loading. Compare its raw positions, not
    /// our interpolated clock, to distinguish a stalled stream from a seek.
    mutating func syncMusic(_ seconds: Double, at now: Double, running: Bool, reset: Bool) {
        let delta = seconds - (musicPosition ?? seconds)
        let restart = reset || musicPosition == nil || delta < -Self.seekTolerance
        let displayed = value(now)
        // Near zero, wait for the first advancing read. On a later stall,
        // hold the last displayed word until the real playhead catches up.
        // The immediate reply to Play can arrive before the position moves.
        let nearStart = seconds < Self.seekTolerance
        let stationary = delta < 0.04 && (holding || (playing && now - sampled >= 0.1))
        let stalled = nearStart || (!restart && (stationary || (holding && seconds < displayed)))
        if running && stalled {
            position = restart ? seconds : displayed
            sampled = now
            playing = true
            holding = true
        } else {
            set(seconds, at: now, running: running, reset: restart || holding)
        }
        musicPosition = seconds
    }
}
