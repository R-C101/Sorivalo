import Cocoa
import SwiftUI

@MainActor
func testPlayerGuide() throws {
    let suite = "Guide-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let p = Preferences(defaults: store)
    expect(!p.setupComplete, "new users get welcome setup before the player guide")
    p.setupComplete = true
    expect(Preferences(defaults: store).setupComplete, "returning users bypass onboarding")
    let steps = GuideStep.allCases
    expect(steps.first?.previous == nil && steps.last?.next == nil, "bounded guide navigation")
    expect(steps.dropFirst().allSatisfy { $0.previous?.next == $0 }, "back and next are reversible")
    expect(
        ControlBar.Page.allCases.map(GuideStep.init) == [.lyrics, .lights, .scene, .timing],
        "each customization panel has its own guide step")
    expect(
        GuideStep.input.instructions(for: .local, blocked: false).contains("automatically")
            && GuideStep.input.instructions(for: .apple, blocked: true).contains("permission")
            && GuideStep.input.instructions(for: .spotify, blocked: false).contains("all audio"),
        "guide explains the current audio source and permission state")
    p.reduceMotion = true
    var commands = 0
    for step in steps {
        if step == .input { p.source = .spotify } else { p.source = .preview }
        let size = NSSize(width: step == .scene ? 880 : 1100, height: step == .scene ? 540 : 690)
        let rect = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: PlayerGuide(p: p, start: step, action: { _ in commands += 1 }))
        host.sizingOptions = []
        host.frame = rect
        host.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        expect(host.frame.size == size, "guide fits the window at \(step.title)")
        guard let rep = host.bitmapImageRepForCachingDisplay(in: rect) else {
            throw CocoaError(.fileReadUnknown)
        }
        host.cacheDisplay(in: rect, to: rep)
        // The middle of the toolbar should contain white glyphs in the
        // spotlight. An incorrect cutout can erase them along with the shade.
        let scale = CGFloat(rep.pixelsHigh) / size.height
        let line = rep.pixelsHigh - Int(51 * scale)
        let visible = stride(from: 0, to: rep.pixelsWide, by: 1).contains { x in
            guard let color = rep.colorAt(x: x, y: line)?.usingColorSpace(.sRGB) else { return false }
            return color.alphaComponent > 0.85 && color.blueComponent > 0.8 && color.redComponent > 0.8
        }
        expect(visible, "highlight leaves the real controls readable at \(step.title)")
        if CommandLine.arguments.contains("--guide-frames") {
            let stage = Stage()
            var frame = Frame()
            frame.orb = .ferro
            frame.light = .coastline
            frame.position = 7.5
            frame.estimateWords = true
            frame.updateBands(nil)
            let preview = bitmap(rep.pixelsWide, rep.pixelsHigh) { c in
                c.scaleBy(x: scale, y: scale)
                stage.render(c, rect, frame, overlay: false, controls: true)
                c.draw(rep.cgImage!, in: rect)
            }
            try NSBitmapImageRep(cgImage: preview).representation(using: .png, properties: [:])!.write(
                to: URL(fileURLWithPath: ".build/guide-\(step.rawValue).png"))
        }
    }
    expect(
        commands == 0 && !p.audio && p.source == .preview && p.orb == .ferro,
        "opening guide steps never changes playback, starts capture or changes styles")
}
