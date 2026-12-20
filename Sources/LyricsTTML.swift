import Foundation

extension Score {
    /// Parses the common vocal subset of AMLL TTML. Translation, romanization
    /// and backing parts are separate tracks and must not become lead vocals.
    static func ttml(_ data: Data) -> Score? {
        guard data.count <= 2_000_000,
            let xml = String(data: data, encoding: .utf8),
            !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY")
        else { return nil }
        let delegate = TimedText()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), !delegate.cues.isEmpty else { return nil }
        return Score(cues: delegate.cues.sorted { $0.start < $1.start })
    }
}

private final class TimedText: NSObject, XMLParserDelegate {
    struct Span {
        let start: Double
        var end: Double?
        var text = ""
    }
    private(set) var cues: [Cue] = []
    private var row = 0
    private var line: Span?
    private var word: Span?
    private var spans: [Span] = []
    private var skippedDepth = 0

    static func seconds(_ input: String?) -> Double? {
        guard let raw = input else { return nil }
        let t: Double
        if raw.hasSuffix("ms") {
            guard let ms = Double(raw.dropLast(2)) else { return nil }
            t = ms / 1000
        } else if raw.hasSuffix("s") {
            guard let seconds = Double(raw.dropLast()) else { return nil }
            t = seconds
        } else {
            let clock = raw.split(separator: ":", omittingEmptySubsequences: false)
            guard (1...3).contains(clock.count) else { return nil }
            var seconds = 0.0
            for field in clock {
                guard let value = Double(field), value >= 0 else { return nil }
                seconds = 60 * seconds + value
            }
            t = seconds
        }
        return (0...86_400).contains(t) ? t : nil
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
        qualifiedName: String?, attributes attrs: [String: String]
    ) {
        if skippedDepth > 0 {
            skippedDepth += 1
            return
        }
        let role = attrs["ttm:role"] ?? attrs["role"] ?? ""
        let tag = name.split(separator: ":").last
        if role == "x-bg" || role == "x-translation" || role == "x-roman" || role == "x-romanization"
            || tag == "head"
        {
            skippedDepth = 1
            return
        }
        if tag == "p" {
            row += 1
            line = Span(start: Self.seconds(attrs["begin"]) ?? -1, end: Self.seconds(attrs["end"]))
            spans = []
        } else if tag == "span", line != nil, let start = Self.seconds(attrs["begin"]) {
            word = Span(start: start, end: Self.seconds(attrs["end"]))
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        guard skippedDepth == 0, line != nil else { return }
        if (line?.text.utf8.count ?? 0) + text.utf8.count > 8192 {
            parser.abortParsing()
            return
        }
        line?.text += text
        word?.text += text
    }

    func parser(
        _ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
        qualifiedName: String?
    ) {
        if skippedDepth > 0 {
            skippedDepth -= 1
            return
        }
        let tag = name.split(separator: ":").last
        if tag == "span", let part = word {
            if !part.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { spans.append(part) }
            word = nil
        } else if tag == "p", let verse = line {
            defer {
                if Task.isCancelled || cues.count > Score.cueLimit { parser.abortParsing() }
            }
            let title = verse.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            line = nil
            guard !title.isEmpty else { return }
            if spans.isEmpty {
                guard verse.start >= 0 else { return }
                cues += Score.estimates(
                    title, start: verse.start, end: verse.end ?? verse.start + 4,
                    row: row, explicitEnd: verse.end != nil)
            } else {
                for (i, span) in spans.enumerated() {
                    let next = i + 1 < spans.count ? spans[i + 1].start : verse.end
                    let end = span.end ?? next ?? span.start + 1
                    guard end > span.start else { continue }
                    let text = span.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    cues.append(
                        Cue(start: span.start, end: end, text: text, line: title, measured: true, row: row))
                }
            }
        }
    }
}
