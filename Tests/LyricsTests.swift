import Foundation

func runLyricsTests() {
    runEstimationTests()
    runWordAlgorithmTests()
    let lrc = Score.lrc("[00:00]Hold that note\n[00:08]For a moment\n[00:11]", duration: 12)
    let exact = lrc.lineSynced()
    expect(
        lrc.hasEstimates && !exact.hasEstimates && exact.quality == "Line timing",
        "line timing is never advertised as words")
    expect(
        exact.cue(at: 7.99)?.text == "Hold that note" && exact.cue(at: 8)?.lineOnly == true,
        "preserve stretched line to the next timestamp")
    expect(
        exact.cue(at: 11.5) == nil && exact.lineSynced().cues == exact.cues,
        "blank instrumental cue and repeat conversion")
    let enhanced = Score.lrc("[00:00]<00:00.00>Stay <00:05.50>here<00:06.30>", duration: 10)
    expect(
        enhanced.hasWordTiming && enhanced.cue(at: 5.49)?.text == "Stay" && enhanced.cue(at: 6.30) == nil,
        "enhanced LRC with exact trailing release")

    let yaml = """
        version: '1.0'
        lines:
          - text: 'Stay here'
            start_ms: 1000
            end_ms: 6800
            words:
              - text: 'Stay '
                start_ms: 1000
              - text: 'here'
                start_ms: 5200
          - text: 'For a moment'
            start_ms: 7000
            end_ms: 10800
        """
    let mixed = Score.words(yaml)?.lineSynced()
    expect(
        mixed?.cue(at: 5.19)?.text == "Stay" && mixed?.cue(at: 5.2)?.text == "here",
        "long note with implicit end tied to next word")
    expect(
        mixed?.cue(at: 9.6)?.text == "For a moment" && mixed?.quality == "Mixed timing",
        "mixed timing preserves only measured words")

    let xml = """
        <tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body><div><p begin="00:00:01.500" end="8s"><span begin="1500ms" end="00:07.0">Hold</span> <span begin="7s" end="8s">on</span><span ttm:role="x-bg"><span begin="3s" end="5s">hey</span></span><span ttm:role="x-translation">extra</span></p></div></body>
        </tt>
        """
    let song = Score.ttml(Data(xml.utf8))
    expect(
        song?.cues.count == 2 && song?.cue(at: 6.99)?.text == "Hold" && song?.cue(at: 7)?.line == "Hold on",
        "TTML long lead vocal excludes translations and backing parts")
    expect(Score.ttml(Data("<!DOCTYPE tt><tt/>".utf8)) == nil, "reject DTD input")
    let wrong = Record(
        trackName: "Afterglow", artistName: "Other", albumName: "Horizon", duration: 20,
        syncedLyrics: nil, hasWordSync: true, lyricsfile: yaml)
    let line = Record(
        trackName: "Afterglow", artistName: "Low Orbit", albumName: "Horizon", duration: 20,
        syncedLyrics: "[00:01]Line", hasWordSync: false, lyricsfile: nil)
    let real = Record(
        trackName: "Afterglow", artistName: "Low Orbit", albumName: "Different", duration: 20,
        syncedLyrics: "[00:00]<00:00>Hold <00:01>on", hasWordSync: false, lyricsfile: nil)
    let matched = Lyrics.match([wrong, line, real], .sample)
    expect(
        matched.hasWordTiming && matched.cues.first?.text == "Hold" && matched.source == "LRCLIB",
        "prefer valid word timing over line-only album match, reject wrong artist")
    let json = #"""
        {"trackName":"Afterglow","artistName":"Low Orbit","albumName":"Horizon","duration":20,
         "plainLyrics":"First line\nSecond line","syncedLyrics":null}
        """#
    let decoded = try! JSONDecoder().decode(Record.self, from: Data(json.utf8))
    let plain = Lyrics.match([decoded], .sample)
    expect(
        plain.plain == "First line\nSecond line" && plain.cues.isEmpty && plain.source == "LRCLIB",
        "untimed lyrics preserve line breaks without inventing timestamps")
    expect(!Lyrics.match([decoded, line], .sample).cues.isEmpty, "prefer synced results over plain lyrics")
    let bom = Score.lrc("\u{FEFF}[00:01]A very long note\n[00:21]", duration: 35).lineSynced()
    expect(
        bom.cue(at: 20.99) != nil && bom.cue(at: 21) == nil,
        "UTF-8 BOM and explicit release after a long hold")
    let silence = Score.lrc("[00:00]Vocal\n[00:03]\n[00:24]Return", duration: 27).lineSynced()
    expect(silence.cue(at: 9) == nil, "do not paint across marked instrumental breaks")
}

/// Diagnostic only. Hand-authored targets are illustrative, not ground truth
/// for real performances. Include an ambiguous long first note deliberately.
private func compareEstimatedOnsets() {
    let examples: [(String, Double, [Double])] = [
        ("We wake up", 1.5, [0, 0.5, 1.0]),
        ("Every little moment", 2.4, [0, 0.8, 1.6]),
        ("I run into tomorrow", 2.8, [0, 0.4, 0.8, 1.6]),
        ("Stay, wait for me", 2.3, [0, 0.86, 1.36, 1.82]),
        ("Take me home", 4.8, [0, 0.45, 0.9]),
        ("Hold me close", 4.8, [0, 3.7, 4.2]),
        ("One two three four", 1.0, [0, 0.25, 0.5, 0.75]),
        ("The end", 20.0, [0, 0.5]),
    ]
    var before = 0.0
    var after = 0.0
    var count = 0
    for (line, duration, target) in examples {
        let words = Score.lrc("[00:00]" + line, duration: duration).cues
        let weights = words.map { word in
            sqrt(Double(word.text.count + 1)) + (word.text.hasSuffix(",") ? 0.45 : 0)
        }
        let unit = min(duration, max(1.4, 0.56 * Double(words.count) + 0.7)) / weights.reduce(0, +)
        var oldStart = 0.0
        for i in words.indices {
            if i > 0 {
                before += abs(oldStart - target[i])
                after += abs(words[i].start - target[i])
                count += 1
            }
            oldStart += unit * weights[i]
        }
    }
    let ms = 1000 / Double(count)
    print(
        "Synthetic estimate comparison (\(count) non-initial onsets): old MAE \(Int((before*ms).rounded())) ms, new MAE \(Int((after*ms).rounded())) ms."
    )
}

private func runEstimationTests() {
    let held = Score.lrc("[00:00]Take me home\n[00:05]", duration: 12)
    expect(
        held.cue(at: 4.95)?.text == "home" && held.cue(at: 5) == nil,
        "sustain estimated final vowel until explicit release")
    let writtenHold = Score.lrc("[00:00]Go goooo now", duration: 5)
    expect(writtenHold.cue(at: 3.5)?.text == "goooo", "written vowel elongation can move the hold mid-line")
    let sung = Score.lrc("[00:00]I follow tomorrow", duration: 2.4).cues
    expect(
        sung[2].start - sung[1].start > sung[1].start - sung[0].start,
        "multi-syllable word receives more time")
    let breath = Score.lrc("[00:00]Stay, stay now", duration: 1.5).cues
    expect(breath[1].start > 0.52, "punctuation leaves room for a breath")
    let gap = Score.lrc("[00:00]We go\n[00:10]Again", duration: 14)
    expect(
        gap.cue(at: 8) == nil && gap.cue(at: 10)?.text == "Again", "estimated words clear during likely solo")
    expect(gap.lineSynced().cue(at: 8)?.text == "We go", "estimator keeps original line-only interval")
    let han = Score.lrc("[00:00]星空", duration: 1)
    expect(
        han.cues.count == 2 && han.lineSynced().cues.count == 1, "Han characters support individual estimates"
    )
    let quick = Score.lrc(
        "[00:00]We sail home\n[00:01]In the dark\n[00:02]Hear me now\n[00:03]Let it go\n[00:07]", duration: 8)
    let slow = Score.lrc(
        "[00:00]We sail home\n[00:02]In the dark\n[00:04]Hear me now\n[00:06]Let it go\n[00:10]", duration: 11
    )
    expect(
        quick.cues[11].start - 3 < slow.cues[11].start - 6, "same uncertain phrase adapts to each song's rate"
    )
    compareEstimatedOnsets()
}

private func runWordAlgorithmTests() {
    let words = Score.lrc("[00:01]I see\n[00:05]\n[00:09]<00:09>So <00:10>long<00:13>", duration: 18)
    let original = Score(cues: words.cues, source: "Test", plain: "I see\nSo long")
    let even = original.estimated(using: .even)
    let length = original.estimated(using: .length)
    expect(original.estimated(using: .adaptive).cues == original.cues, "adaptive preserves the parsed score")
    expect(
        even.cues[1].start == 3 && length.cues[1].start == 2,
        "even spacing and word length redistribute the same interval")
    expect(
        length.cues[0].end == length.cues[1].start && length.cues[1].end == 5,
        "redistribution keeps contiguous words and exact release")
    expect(
        even.cues.suffix(2) == original.cues.suffix(2) && length.cues.suffix(2) == original.cues.suffix(2),
        "all algorithms respect genuine word timing")
    expect(
        even.source == original.source && even.plain == original.plain && even.quality == original.quality,
        "algorithm changes preserve provenance and plain text")
    let gap = Score.lrc("[00:00]I see\n[00:10]Away", duration: 13)
    let adjusted = gap.estimated(using: .length)
    expect(
        adjusted.cues[1].end == gap.cues[1].end && adjusted.cue(at: 8) == nil,
        "redistribution does not fill inferred instrumental gaps")
    let collapsed = original.lineSynced()
    expect(
        collapsed.estimated(using: .even).cues == collapsed.cues && even.lineSynced().cues == collapsed.cues
            && length.lineSynced().cues == collapsed.cues,
        "line-only mode and original row identities are unchanged")
}
