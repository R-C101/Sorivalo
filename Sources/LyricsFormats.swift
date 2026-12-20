import Foundation

extension Score {
    private static func seconds(_ raw: Substring) -> Double? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let m = Int(parts[0]), (0...999).contains(m),
            let s = Double(parts[1]), (0..<60).contains(s)
        else { return nil }
        return Double(m) * 60 + s
    }

    static func lrc(_ body: String, duration: Double) -> Score {
        var rows: [(Double, String)] = []
        var offset = 0.0
        guard body.utf8.count <= 2_000_000 else { return Score() }
        for raw in body.split(whereSeparator: \.isNewline) {
            // Bound repeated timestamp expansion and per-row layout work for imported files.
            guard raw.utf8.count <= 8192 else { continue }
            let cleaned = raw.trimmingCharacters(
                in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            var rest = cleaned[...]
            var stamps: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                if let time = seconds(tag) { stamps.append(time) }
                if tag.hasPrefix("offset:"), let ms = Double(tag.dropFirst(7)), abs(ms) < 86_400_000 {
                    offset = ms / 1000
                }
                rest = rest[rest.index(after: end)...]
            }
            let line = rest.trimmingCharacters(in: .whitespaces)
            guard stamps.count <= 128, rows.count + stamps.count <= 20_000 else { return Score() }
            for stamp in stamps { rows.append((stamp, line)) }
        }
        rows.sort { $0.0 < $1.0 }
        let estimator = LyricEstimator(song: rows)
        var result: [Cue] = []
        for i in rows.indices {
            let (time, line) = rows[i]
            let next = i + 1 < rows.count ? rows[i + 1].0 : (duration > time ? duration : time + 5)
            guard next > time, !line.isEmpty else { continue }
            let boundary = next - offset
            if let enhanced = enhancedLRC(line, start: time, end: next, offset: offset, row: i) {
                result += enhanced
            } else {
                let clear = i + 1 < rows.count && rows[i + 1].1.isEmpty
                result += estimator.cues(
                    line, start: time - offset, end: boundary, row: i, explicitEnd: clear)
            }
            if Task.isCancelled || result.count > cueLimit { return Score() }
        }
        return Score(cues: result)
    }

    /// Enhanced LRC encodes each word's absolute start, e.g. <00:01.200>Go.
    /// A trailing time tag gives us the final word's exact release.
    private static func enhancedLRC(
        _ line: String, start: Double, end: Double,
        offset: Double, row: Int
    ) -> [Cue]? {
        guard line.contains("<") else { return nil }
        var rest = line[...]
        var time = start
        var parts: [(Double, String)] = []
        var title = ""
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let chunk = String(rest[..<open])
            let stamp = rest[rest.index(after: open)..<close]
            guard let next = seconds(stamp), next >= time, next <= end else { return nil }
            if !chunk.trimmingCharacters(in: .whitespaces).isEmpty {
                parts.append((time, chunk))
            }
            title += chunk
            rest = rest[rest.index(after: close)...]
            time = next
        }
        let final = rest.trimmingCharacters(in: .whitespaces)
        if !final.isEmpty {
            parts.append((time, final))
            title += rest
            time = end
        }
        guard !parts.isEmpty, title != line else { return nil }
        let display = title.trimmingCharacters(in: .whitespaces)
        return parts.indices.compactMap { i in
            let next = i + 1 < parts.count ? parts[i + 1].0 : time
            guard next > parts[i].0 else { return nil }
            return Cue(
                start: parts[i].0 - offset, end: next - offset,
                text: parts[i].1.trimmingCharacters(in: .whitespaces),
                line: display, measured: true, row: row)
        }
    }

}
