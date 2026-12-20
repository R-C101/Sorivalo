import Cocoa

func testWordMotion() {
    let cues = (0..<300).map { i in
        Cue(
            start: Double(i) * 0.5, end: Double(i) * 0.5 + 0.3,
            text: "word", line: "One word", measured: true, row: i / 2)
    }
    let plan = WordStep.plan(cues)
    expect(plan == WordStep.plan(cues), "Drift and Shuffle reconstruct the same path on seek")
    expect(
        Set(plan.map(\.motion)) == Set(WordMotion.allCases.filter { $0 != .shuffle })
            && zip(plan, plan.dropFirst()).allSatisfy { $0.motion != $1.motion },
        "shuffle uses every transition without consecutive repeats")
    let compact = CGRect(x: 12, y: 40, width: 300, height: 180)
    expect(
        plan.allSatisfy {
            $0.center(in: compact, scale: 1, drift: true) == CGPoint(x: compact.midX, y: compact.midY)
        },
        "Drift stays centered in compact spaces")
    for width in [1100, 1728, 3840] {
        let bounds = CGRect(x: 0, y: 0, width: width, height: width * 9 / 16)
        var frame = Frame()
        frame.lyrics = .drift
        for artwork in [true, false] {
            frame.showArtwork = artwork
            let layout = StageLayout(bounds, frame: frame, overlay: false, controls: true, safeBottom: 0)
            let area = layout.text
            let points = plan.map { $0.center(in: area, scale: layout.lyricScale, drift: true) }
            let hops = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
            expect(
                points.allSatisfy { area.contains($0) } && hops.max()! <= 112 * layout.lyricScale
                    && hops.max()! > 10, "Drift bounds consecutive moves at \(width) with artwork \(artwork)")
        }
    }
    let fast = [
        Cue(start: 1, end: 1.06, text: "A", line: "A B", measured: true),
        Cue(start: 1.06, end: 2, text: "B", line: "A B", measured: true),
    ]
    let step = WordStep.plan(fast)[1].point
    expect(
        hypot(step.x, step.y) < 0.1 && WordStep.progress(fast, index: 0, time: 1, reduced: false) == 1,
        "rapid syllables move less and skip transitions too short to read")
    expect(
        WordStep.progress(cues, index: 1, time: 0.5, reduced: true) == 1
            && WordStep.progress(cues, index: 1, time: 0.75, reduced: false) == 1,
        "words settle before mid-cue or immediately with Reduce Motion")
    testWordFrames()
}

private func testWordFrames() {
    let stage = Stage()
    var frame = Frame()
    frame.showWordLine = false
    frame.score = Score.lrc("[00:00]Long <00:01>summer <00:02>nights<00:03>", duration: 4)
    func pixels(_ time: Double) -> Data {
        frame.position = time
        let image = bitmap(540, 364) { c in
            stage.lyrics(c, frame, CGRect(x: 0, y: 0, width: 540, height: 364), scale: 1, overlay: false)
        }
        return image.dataProvider!.data! as Data
    }
    for style in [Typography.words, .drift] {
        frame.lyrics = style
        var midpoints = Set<Data>()
        for motion in WordMotion.allCases where motion != .shuffle {
            frame.wordMotion = motion
            let previous = pixels(0.99)
            let next = pixels(1.4)
            expect(
                previous == pixels(1) && previous != next && next == pixels(1.99),
                "\(style.rawValue) \(motion.rawValue) starts with the prior word and holds the new word")
            midpoints.insert(pixels(1.065))
        }
        expect(midpoints.count == 4, "\(style.rawValue) renders four distinct handoffs")
    }
    frame.reduced = true
    let settled = pixels(1.45)
    frame.lyrics = .words
    expect(settled == pixels(1), "Reduce Motion centers Drift with no outgoing text")
    frame.reduced = false
    for style in Typography.allCases where style.hasWordLine {
        frame.lyrics = style
        frame.showWordLine = true
        let captioned = pixels(1.4)
        frame.showWordLine = false
        let hidden = pixels(1.4)
        expect(
            hidden != captioned && hidden.contains(where: { $0 != 0 }),
            "\(style.rawValue) hides the caption while preserving the scene")
    }
    frame.lyrics = .drift
    frame.score = Score.lrc("[00:00]Still here", duration: 5).lineSynced()
    expect(pixels(2).contains(where: { $0 != 0 }), "hiding the caption preserves a line-only lyric")
}
