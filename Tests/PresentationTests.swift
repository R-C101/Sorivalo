import Cocoa

func runPresentationTests() {
    let window = CGRect(x: 0, y: 0, width: 1100, height: 690)
    let full = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let crop = Backdrop.aspectFill(CGSize(width: 640, height: 640), in: window)
    expect(
        crop.contains(window) && crop.width == crop.height && crop.midY == window.midY,
        "background covers the window without distortion")
    var frame = Frame()
    frame.configurePresentation(orb: .off, lyrics: .messages, artwork: true, visualizerOnly: true)
    expect(
        frame.orb == .ferro && frame.lyrics == .off && !frame.showArtwork,
        "visualizer only resolves a default orb and hides the text")
    for bounds in [window, full] {
        let layout = StageLayout(bounds, frame: frame, overlay: false, controls: true, safeBottom: 0)
        let hidden = StageLayout(bounds, frame: frame, overlay: false, controls: false, safeBottom: 0)
        let orb = layout.visualizerFrame(controls: true)
        expect(
            orb.midX == bounds.midX && orb.midY == bounds.midY && layout.header.isEmpty
                && layout.timeline.isEmpty && orb == hidden.visualizerFrame(controls: false),
            "centered visualizer stays still when controls hide at \(Int(bounds.width)) pt")
    }
    frame.configurePresentation(orb: .torus, lyrics: .sky, artwork: true, visualizerOnly: true)
    expect(frame.orb == .torus && frame.lyrics == .off, "chosen visualizer takes precedence")
    frame.configurePresentation(orb: .off, lyrics: .messages, artwork: true, visualizerOnly: false)
    expect(frame.orb == .off && frame.lyrics == .messages && frame.showArtwork, "restore listening layout")
    for bounds in [window, full, CGRect(x: 0, y: 0, width: 3840, height: 2160)] {
        for orb in Orb.allCases where orb != .off {
            var overlayFrame = Frame()
            for (artwork, solo) in [(true, false), (false, false), (true, true)] {
                overlayFrame.configurePresentation(
                    orb: orb, lyrics: .words, artwork: artwork, visualizerOnly: solo)
                let overlay = StageLayout(
                    bounds, frame: overlayFrame, overlay: true, controls: false, safeBottom: 85)
                let field = overlay.field(for: overlayFrame, controls: false)
                let fullField = orb == .tesla || orb == .lava
                expect(
                    field.subject.midX == bounds.midX && field.subject.midY == bounds.midY
                        && field.radius == min(bounds.width, bounds.height) / 2
                        && (fullField ? field.rect == bounds : field.rect.width == field.rect.height)
                        && overlay.art.maxY < bounds.midY && overlay.art.minY >= 85,
                    "overlay keeps \(orb.rawValue) centered above an independent album strip")
            }
        }
    }
    let words = ["See", "the", "lights", "connect"]
    let score = Score(
        cues: words.enumerated().map { i, word in
            Cue(
                start: Double(i), end: Double(i + 1), text: word, line: words.joined(separator: " "),
                measured: true)
        })
    let area = CGRect(x: 0, y: 0, width: 500, height: 300)
    func chart(_ t: Double, reduced: Bool = false) -> [Constellation.Star] {
        let phrase = Phrase(score, t, style: .sky, reduced: reduced)!
        return Constellation(phrase, score: score, area: area, time: t, reduced: reduced).stars
    }
    let first = chart(1.6)
    let last = chart(3.2)
    expect(first.map(\.word) == ["See", "the"] && last.map(\.word) == words, "one star per sung word")
    expect(
        last.prefix(2).map(\.point) == first.map(\.point) && last.allSatisfy { area.contains($0.point) },
        "existing stars stay in place as the lyric grows")
    expect(
        chart(1.6).map(\.point) == first.map(\.point)
            && chart(1.01, reduced: true).allSatisfy { $0.reveal == 1 },
        "constellation seeks deterministically and respects reduced motion")
    let line = Score(cues: [
        Cue(start: 0, end: 3, text: "See the lights", line: "See the lights", measured: false, lineOnly: true)
    ])
    let single = Phrase(line, 0.3, style: .sky)!
    expect(
        Constellation(single, score: line, area: area, time: 0.3, reduced: false).stars.count == 3,
        "line-only constellations show all words at once")
}
