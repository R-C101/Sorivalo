import Foundation

func runSceneTests() {
    testBubbleMotion()
    let score = Score(cues: [
        Cue(start: 0, end: 0.5, text: "Stay", line: "Stay here!", measured: true, row: 0),
        Cue(start: 0.5, end: 0.57, text: "here", line: "Stay here!", measured: true, row: 0),
        Cue(start: 1, end: 1.08, text: "Stay", line: "Stay here!", measured: true, row: 1),
        Cue(start: 1.08, end: 1.8, text: "here", line: "Stay here!", measured: true, row: 1),
        Cue(start: 8, end: 9, text: "New", line: "New", measured: true, row: 2),
    ])
    expect(
        Phrase(score, 0.55, style: .type)?.typedText(reduced: false) == "Stay here!",
        "typewriter finishes a short word including punctuation before the cue ends")
    expect(
        Phrase(score, 0.51, style: .type)?.typedText(reduced: true) == "Stay here!",
        "typewriter respects reduced motion")
    let held = Phrase(score, 0.9, style: .messages)
    expect(
        held?.isHeld == true && held?.through == "Stay here!" && score.cue(at: 0.9) == nil,
        "show the whole message during a rest without changing audio timing")
    let arrival = Phrase(score, 1, style: .messages)
    expect(
        arrival?.history.map(\.row) == [1, 0] && arrival?.arrival == 0,
        "keep the previous bubble in place when a repeated phrase starts")
    let fast = Phrase(score, 1.09, style: .messages)!
    expect(fast.arrival > fast.wordArrival && fast.arrival < 1, "rapid words don't restart a row transition")
    expect(Phrase(score, 1.09, style: .messages, reduced: true)?.arrival == 1, "reduce motion skips scrolling")
    expect(Phrase(score, 0.1, style: .messages)?.history.count == 1, "seeking back clears future text")
    let longRest = Score(cues: [
        Cue(start: 1, end: 1.2, text: "Stay", line: "Stay here", measured: true, row: 0),
        Cue(start: 2, end: 2.1, text: "here", line: "Stay here", measured: true, row: 0),
        Cue(start: 32, end: 33, text: "Next", line: "Next", measured: true, row: 1),
    ])
    var frame = Frame()
    frame.score = longRest
    frame.offset = -0.2
    for style in Typography.allCases where style != .off {
        frame.lyrics = style
        frame.position = 32.19
        let last = Phrase(longRest, 31.99, style: style)
        expect(
            frame.cue == nil && frame.visualCue?.text == "here" && last?.isHeld == true
                && last?.through == "Stay here" && Phrase(longRest, 1.9, style: style)?.current.text == "Stay",
            "\(style.rawValue) holds across rests within and between lines")
        frame.position = 32.2
        expect(
            frame.visualCue?.text == "Next" && Phrase(longRest, 32, style: style)?.history.last?.text == "here"
                && Phrase(longRest, 60, style: style)?.current.text == "Next"
                && Phrase(longRest, 0.99, style: style) == nil,
            "\(style.rawValue) switches on the next start, holds the outro and clears on seek to intro")
    }
    frame.lyrics = .off
    expect(frame.visualCue == nil && Phrase(longRest, 4, style: .off) == nil, "Off stays blank")
    let lineOnly = Score.lrc("[00:01.00]First line\n[00:03.00]\n[00:17.00]Second line", duration: 20)
        .lineSynced()
    expect(
        Typography.allCases.filter { $0 != .off }.allSatisfy {
            Phrase(lineOnly, 16.99, style: $0)?.through == "First line"
                && Phrase(lineOnly, 17, style: $0)?.through == "Second line"
        }, "line-only lyrics hold through explicit timed gaps")
    let before = Phrase(longRest, 31.99, style: .messages)!.bubbles(overlay: false)
    let after = Phrase(longRest, 32, style: .messages)!.bubbles(overlay: false)
    expect(
        before.first?.text == after.first?.text && before.first?.offset == after.first?.offset,
        "long rests preserve bubble transition geometry")

}

private func testBubbleMotion() {
    let score = Score(
        cues: (0..<6).map { row in
            let line = "Message \(row)"
            return Cue(
                start: Double(row), end: Double(row) + 0.75, text: line,
                line: line, measured: false, row: row, lineOnly: true)
        })
    for overlay in [false, true] {
        func bubbles(_ t: Double) -> [Phrase.Bubble] {
            Phrase(score, t, style: .messages)!.bubbles(overlay: overlay)
        }
        for t in [1.0, 2, 3, 4, 5] {
            let before = bubbles(t - 0.001)
            let atStart = bubbles(t)
            let continuous =
                before.count == atStart.count
                && zip(before, atStart).allSatisfy { old, new in
                    old.text == new.text && old.offset == new.offset && old.opacity == new.opacity
                        && old.scale == new.scale && old.outgoing == new.outgoing
                }
            expect(
                continuous && bubbles(t + 0.1)[1].offset > atStart[0].offset,
                "Message \(Int(t)) scrolls up from its previous position in \(overlay ? "overlay" : "window")")
        }
    }
}
