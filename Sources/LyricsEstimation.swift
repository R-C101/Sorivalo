import Foundation

/// An approximation for *untimed* words, never a substitute for vocal alignment.
/// Runs once during parsing. No audio, timers, or work on the drawing thread.
struct LyricEstimator {
    private static let fallbackSecondsPerUnit = 0.38
    private let secondsPerUnit: Double

    init(song rows: [(Double, String)] = []) {
        // Estimate a typical rate from multi-word rows bounded by actual
        // timestamps. A long instrumental, intro or outro shouldn't slow down
        // every other verse. Avoid repeatedly parsing duplicated chorus tags.
        var samples: [Double] = []
        var units: [String: Double] = [:]
        for (current, next) in zip(rows, rows.dropFirst()) {
            let span = next.0 - current.0
            guard (0.5...10).contains(span), !current.1.contains("<") else { continue }
            if units[current.1] == nil {
                let words = Self.tokens(current.1)
                units[current.1] = words.count < 3 ? 0 : words.map { Self.prosody($0).weight }.reduce(0, +)
            }
            guard let total = units[current.1], total > 0 else { continue }
            let interval = span / total
            if (0.10...0.85).contains(interval) { samples.append(interval) }
        }
        samples.sort()
        secondsPerUnit = samples.count < 3 ? Self.fallbackSecondsPerUnit : samples[samples.count / 2]
    }

    private static func tokens(_ line: String) -> [String] {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        // One Han character generally represents one syllable. Avoid splitting
        // grapheme clusters in scripts with combined vowel marks or accents.
        if words.count == 1, line.unicodeScalars.allSatisfy({ (0x3400...0x9FFF).contains($0.value) }) {
            return line.map(String.init)
        }
        return words
    }

    private static func prosody(_ token: String) -> (weight: Double, hold: Int) {
        let word = token.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        ).filter(\.isLetter)
        let pause: Double
        switch token.last {
        case ".", "!", "?", "…", "—": pause = 0.85
        case ",", ";", ":": pause = 0.50
        default: pause = 0
        }
        guard !word.isEmpty else { return (0.45 + pause, 0) }
        guard word.utf8.allSatisfy({ (97...122).contains($0) }) else {
            return (0.45 + 0.55 * Double(word.count) + pause, 0)
        }
        var syllables = 0
        var repeats = 0
        var longestRepeat = 0
        var previous: Character?
        var inVowel = false
        for c in word {
            let vowel = "aeiou".contains(c) || (c == "y" && previous != nil)
            if vowel && !inVowel { syllables += 1 }
            repeats = vowel && c == previous ? repeats + 1 : 0
            longestRepeat = max(longestRepeat, repeats)
            previous = c
            inVowel = vowel
        }
        // Silent e in words like "drive", but preserve the second vowel in "little".
        if word.hasSuffix("e"), !word.hasSuffix("le"), !word.hasSuffix("ee"), syllables > 1 {
            syllables -= 1
        }
        let syllableWeight = 0.8 * Double(max(1, syllables))
        let lengthWeight = 0.12 * sqrt(Double(word.count))
        let hold = min(5, max(0, longestRepeat - 1))
        return (syllableWeight + lengthWeight + 0.4 * Double(hold) + pause, hold)
    }

    func cues(_ line: String, start: Double, end: Double, row: Int, explicitEnd: Bool) -> [Cue] {
        guard end > start else { return [] }
        let tokens = Self.tokens(line)
        guard !tokens.isEmpty else { return [] }
        let duration = end - start
        // Keep the line-only view independent of word estimation. Long gaps
        // without explicit end markers cannot reliably distinguish a solo
        // from a held note.
        let lineEnd = explicitEnd || duration <= 12 ? end : start + min(10, max(5, Double(tokens.count)))
        let parts = tokens.map(Self.prosody)
        let total = parts.reduce(0) { $0 + $1.weight }
        let holds = parts.reduce(0) { $0 + $1.hold }
        let typical = secondsPerUnit * total
        let likelyBreak = !explicitEnd && holds == 0 && duration > max(5.5, 3.4 * typical)
        let voiced = likelyBreak ? min(lineEnd - start, typical * 1.25 + 0.6) : lineEnd - start

        // Fast phrases share the complete interval. On an unusually long
        // line, allow some slowing. A written stretch like "goooo" is a
        // stronger cue than the usual guess of a sustained final note.
        let excess = max(0, voiced - 1.25 * typical)
        let seconds = (voiced - 0.85 * excess) / total
        var cursor = start
        return tokens.indices.map { i in
            let sustain = 0.85 * excess * Double(parts[i].hold) / Double(max(1, holds))
            let next = i == tokens.count - 1 ? start + voiced : cursor + parts[i].weight * seconds + sustain
            defer { cursor = next }
            return Cue(
                start: cursor, end: next, text: tokens[i], line: line,
                measured: false, row: row, lineEnd: lineEnd)
        }
    }
}

extension Score {
    /// Fallback for isolated line-only rows inside mixed TTML/Lyricsfile data.
    static func estimates(_ line: String, start: Double, end: Double, row: Int, explicitEnd: Bool = false)
        -> [Cue]
    {
        LyricEstimator().cues(line, start: start, end: end, row: row, explicitEnd: explicitEnd)
    }
}

enum WordAlgorithm: String, CaseIterable {
    case adaptive = "Adaptive"
    case even = "Even spacing"
    case length = "Word length"

    fileprivate func units(for text: String) -> Int {
        self == .length ? max(1, text.count) : 1
    }
}

extension Score {
    /// Always apply to the original parsed score. Its adaptive estimates
    /// already determine the vocal interval and any instrumental gap. Change
    /// only the internal boundaries of contiguous estimated words.
    func estimated(using algorithm: WordAlgorithm) -> Score {
        guard hasEstimates, algorithm != .adaptive else { return self }
        var output = cues
        var start = 0
        while start < cues.count {
            let first = cues[start]
            guard !first.measured, !first.lineOnly else {
                start += 1
                continue
            }
            var limit = start + 1
            while limit < cues.count, cues[limit].row == first.row,
                !cues[limit].measured, !cues[limit].lineOnly
            {
                limit += 1
            }
            defer { start = limit }
            guard limit - start > 1 else { continue }

            let end = cues[limit - 1].end
            // Do not move onsets past an overlapping vocal. The score's
            // binary search depends on all start timestamps being sorted.
            guard end > first.start, limit == cues.count || end <= cues[limit].start else { continue }
            let units = cues[start..<limit].reduce(0) { $0 + algorithm.units(for: $1.text) }
            let interval = (end - first.start) / Double(units)
            var used = 0
            var cursor = first.start
            for i in start..<limit {
                let cue = cues[i]
                used += algorithm.units(for: cue.text)
                let next = i == limit - 1 ? end : first.start + Double(used) * interval
                output[i] = Cue(
                    start: cursor, end: next, text: cue.text, line: cue.line, measured: false,
                    row: cue.row, lineEnd: cue.lineEnd)
                cursor = next
            }
        }
        return Score(cues: output, source: source, plain: plain)
    }
}
