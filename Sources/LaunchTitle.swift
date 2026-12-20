import AVFAudio
import Cocoa

/// A temporary cover on the destination view. There is no second splash
/// window, startup timer blocking the main thread, or extra audio tap.
@MainActor
final class LaunchTitle: NSView {
    private var player: AVAudioPlayer?
    private var link: CADisplayLink?
    private var start = 0.0
    private var time = 0.0
    private var reduced = false
    private var overlay = false

    /// SwiftUI manages the subview order inside NSHostingView. Keep the
    /// launch surface and hosted content as siblings under an AppKit parent.
    static func container(for content: NSView, size: CGSize) -> NSView {
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        return container
    }

    static func present(over host: NSView, style: LaunchStyle, reduced: Bool) -> LaunchTitle? {
        guard style != .off else { return nil }
        let title = LaunchTitle(frame: host.bounds)
        title.overlay = (host as? Canvas)?.overlay == true
        title.reduced = reduced || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        title.autoresizingMask = [.width, .height]
        title.wantsLayer = true
        host.addSubview(title, positioned: .above, relativeTo: nil)
        if style == .sound, let url = Bundle.main.url(forResource: "Launch", withExtension: "wav") {
            title.player = try? AVAudioPlayer(contentsOf: url)
            title.player?.prepareToPlay()
        }
        let link = title.displayLink(target: title, selector: #selector(advance))
        title.link = link
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        // A hidden window can suspend its display link.
        DispatchQueue.main.asyncAfter(deadline: .now() + LaunchCue.duration + 0.15) { [weak title] in
            title?.dismiss()
        }
        return title
    }

    @objc private func advance() {
        if start == 0 {
            start = CACurrentMediaTime()
            if let player, !player.play() { self.player = nil }
        }
        let elapsed = CACurrentMediaTime() - start
        if elapsed >= LaunchCue.duration {
            dismiss()
            return
        }
        if let player, player.isPlaying { time = player.currentTime } else { time = elapsed }
        if !reduced {
            alphaValue = min(1, max(0, (LaunchCue.duration - time) / 0.24))
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) { dismiss() }

    func dismiss() {
        link?.invalidate()
        link = nil
        player?.stop()
        player = nil
        removeFromSuperview()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { link?.invalidate() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        Self.paint(c, in: bounds, time: reduced ? 1.08 : time, overlay: overlay)
    }

    static func paint(_ c: CGContext, in rect: CGRect, time: Double, overlay: Bool = false) {
        c.saveGState()
        defer { c.restoreGState() }
        if overlay {
            c.clear(rect)
        } else {
            c.setFillColor(rgb(0x080611).cgColor)
            c.fill(rect)
        }
        c.translateBy(x: rect.midX, y: rect.midY)
        let scale = min(overlay ? 1 : 3, rect.width / 1100, rect.height / 650)
        guard scale > 0 else { return }
        c.scaleBy(x: scale, y: scale)
        let bass = LaunchCue.bass(time)
        let shimmer = LaunchCue.shimmer(time)
        let attack = 1 - exp(-max(0, time - LaunchCue.impact) * 12)
        let radius = 380 + 260 * bass + 130 * shimmer
        let cool = rgb(0x986aff)
        let hot = rgb(0xff9663)
        for (sign, color) in [(-1.0, cool), (1.0, hot)] {
            let p = CGPoint(x: sign * (120 + 155 * attack), y: -48)
            c.drawRadialGradient(
                gradient([
                    color.withAlphaComponent(0.15 + 0.24 * bass + 0.09 * shimmer),
                    color.withAlphaComponent(0),
                ]),
                startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
        }

        // Mirror the kick as a pair of travelling wave packets. Successive
        // filaments lag behind the front and settle into a fine horizon.
        let width = 36 + 570 * attack
        let front = 35 + 358 * (1 - exp(-max(0, time - LaunchCue.impact) * 3.1))
        c.setBlendMode(.screen)
        let light = gradient(
            [cool.withAlphaComponent(0), cool, .white, hot, hot.withAlphaComponent(0)],
            [0, 0.23, 0.5, 0.77, 1])
        for i in 0...30 {
            let lag = Double(i) / 30
            let path = CGMutablePath()
            for j in -120...120 {
                let x = width * Double(j) / 120
                let d = abs(x) - front + lag * 92
                let wave = sin(d * 0.023 - lag * 1.2 + time * 2)
                let fine = sin(d * 0.038 + lag * 3.1 - time * 5)
                let energy = wave * (26 + 164 * bass) + fine * 84 * shimmer
                let y = -60 + energy * exp(-d * d / 24000) * (1 - lag * 0.51)
                let point = CGPoint(x: x, y: y)
                if j == -120 { path.move(to: point) } else { path.addLine(to: point) }
            }
            c.saveGState()
            c.addPath(path)
            c.setLineWidth(i == 0 ? 1.6 : 0.84)
            c.replacePathWithStrokedPath()
            c.clip()
            c.setAlpha(i == 0 ? 0.90 : 0.39 - lag * 0.32)
            c.drawLinearGradient(
                light,
                start: CGPoint(x: -width, y: 0), end: CGPoint(x: width, y: 0), options: [])
            c.restoreGState()
        }
        c.setBlendMode(.normal)
        // The bass belongs to the mark alone. Unfold the name on the second note.
        let phase = min(1, max(0, (time - LaunchCue.answer) / 0.54))
        let unfold = phase * phase * (3 - 2 * phase)
        let font = NSFont(name: "AvenirNext-Bold", size: 88) ?? NSFont.boldSystemFont(ofSize: 88)
        let title = NSAttributedString(
            string: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Sorivalo",
            attributes: [
                .font: font, .kern: -2.4,
                .foregroundColor: Color.white,
            ])
        let size = 86 + (1 - unfold) * (20 + 24 * bass)
        let gap = 21.0
        let widthToReveal = title.size().width * unfold
        let x = -(widthToReveal + gap * unfold) / 2
        let y = 28.0 + 6 * bass
        GrooveMark.draw(in: c, center: CGPoint(x: x, y: y), size: size)
        guard unfold > 0 else { return }
        let leading = x + size / 2 + gap
        c.clip(to: CGRect(x: leading, y: y - 80, width: widthToReveal + 2, height: 160))
        c.setAlpha(min(1, unfold * 3))
        title.draw(at: CGPoint(x: leading - 16 * (1 - unfold), y: y - 63))
    }
}
