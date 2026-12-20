import Foundation

extension Score {
    // Read the simple block sequences emitted by LRCLIB. Unsupported YAML falls back to syncedLyrics.
    static func words(_ yaml: String) -> Score? {
        struct Item {
            var text = ""
            var start: Double?
            var end: Double?
            mutating func read(_ field: String) {
                let pair = field.split(separator: ":", maxSplits: 1)
                guard pair.count == 2 else { return }
                let raw = pair[1].trimmingCharacters(in: .whitespaces)
                let ms = Int(raw).map { Double($0) / 1000 }
                switch pair[0] {
                case "start_ms": start = ms
                case "end_ms": end = ms
                case "text":
                    if raw.hasPrefix("'") && raw.hasSuffix("'") {
                        text = String(raw.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
                    } else if raw.hasPrefix("\"") {
                        text = (try? JSONDecoder().decode(String.self, from: Data(raw.utf8))) ?? ""
                    } else if !raw.hasPrefix("|") && !raw.hasPrefix(">") {
                        text = raw
                    }
                default: break
                }
            }
        }
        guard yaml.utf8.count < 1_500_000 else { return nil }
        var started = false
        var inWords = false
        var indent: Int?
        var rows: [(Item, [Item])] = []
        var line = Item()
        var parts: [Item] = []
        for raw in yaml.split(whereSeparator: \.isNewline) {
            guard raw.utf8.count <= 8192, parts.count < 1024, rows.count <= 20_000 else { return nil }
            let depth = raw.prefix { $0 == " " }.count
            var field = raw.trimmingCharacters(in: .whitespaces)
            if !started {
                started = field == "lines:"
                continue
            }
            if field.isEmpty || field.hasPrefix("#") { continue }
            if depth == 0 && !field.hasPrefix("- ") { break }
            if field.hasPrefix("- ") {
                field = String(field.dropFirst(2))
                if indent == nil { indent = depth }
                if depth == indent {
                    if !line.text.isEmpty || !parts.isEmpty { rows.append((line, parts)) }
                    line = Item()
                    parts = []
                    inWords = false
                } else if inWords {
                    parts.append(Item())
                }
            } else if let indent, depth == indent + 2 {
                inWords = false
            }
            if field == "words:" {
                inWords = true
                continue
            }
            if inWords && !parts.isEmpty { parts[parts.count - 1].read(field) } else { line.read(field) }
        }
        if !line.text.isEmpty || !parts.isEmpty { rows.append((line, parts)) }
        var cues: [Cue] = []
        for i in rows.indices {
            let (row, words) = rows[i]
            let title = row.text.isEmpty ? words.map(\.text).joined() : row.text
            let next = i + 1 < rows.count ? (rows[i + 1].0.start ?? rows[i + 1].1.first?.start) : nil
            if words.isEmpty && !title.isEmpty {
                guard let start = row.start else { return nil }
                cues += estimates(
                    title, start: start, end: row.end ?? next ?? (start + 4),
                    row: i, explicitEnd: row.end != nil)
            }
            for j in words.indices {
                let w = words[j]
                let text = w.text.trimmingCharacters(in: .whitespaces)
                if text.isEmpty { continue }
                guard let start = w.start, start >= 0 else { return nil }
                let following = j + 1 < words.count ? words[j + 1].start : (row.end ?? next)
                let end = w.end ?? following ?? start + 1
                guard end >= start else { return nil }
                cues.append(
                    Cue(
                        start: start, end: max(start + 0.01, end), text: text, line: title, measured: true,
                        row: i))
            }
            guard !Task.isCancelled, cues.count <= cueLimit else { return nil }
        }
        guard cues.contains(where: \.measured) else { return nil }
        return Score(cues: cues.sorted { $0.start < $1.start })
    }
}
