import Cocoa

/// Shared geometry for the live compositor and the deterministic image exports.
/// Coordinates are points in AppKit's unflipped coordinate system.
struct StageLayout: Equatable {
    let overlay: Bool
    let visualizerOnly: Bool
    let scale: CGFloat
    let lyricScale: CGFloat
    let bounds: CGRect
    let text: CGRect
    let art: CGRect
    var header: CGRect = .zero
    var timeline: CGRect = .zero
    var clock: CGRect = .zero

    init(_ bounds: CGRect, frame: Frame, overlay: Bool, controls: Bool, safeBottom: CGFloat) {
        self.bounds = bounds
        self.overlay = overlay
        visualizerOnly = frame.visualizerOnly
        let w = bounds.width
        let h = bounds.height
        let ratio = min(w / 1100, h / 650)
        let s = overlay ? min(1.5, max(0.8, ratio)) : ratio
        scale = s
        lyricScale = s * (!overlay && !frame.showArtwork ? 1.19 : 1)
        if overlay {
            let bottom = safeBottom + 35 * s
            art = CGRect(x: 40 * s, y: bottom, width: 61 * s, height: 61 * s)
            let inset = frame.showArtwork ? w * 0.27 : w * 0.12
            text = CGRect(x: inset, y: bottom, width: w - 2 * inset, height: 192 * s)
            return
        }

        // Keep the album and lyrics stationary as the controls hide on mouse idle.
        let center = h * 0.5 + 27
        let side = 326 * s
        art = CGRect(x: w * 0.093, y: center - side / 2 + 47 * s, width: side, height: side)
        if frame.showArtwork {
            timeline = CGRect(x: art.minX, y: art.minY - 100 * s, width: side, height: 3 * s)
            clock = CGRect(x: timeline.minX, y: timeline.minY - 20 * s, width: side, height: 0)
        }
        let start = frame.showArtwork ? art.maxX + w * 0.048 : w * 0.08
        let width = frame.showArtwork ? w * 0.934 - start : w * 0.84
        text = CGRect(x: start, y: center - 182 * lyricScale, width: width, height: 364 * lyricScale)
        if controls && !visualizerOnly {
            header = CGRect(x: 0, y: h - 47 * s - 18 * s, width: w, height: 36 * s)
        }
    }

    /// With no album panel, let the visualizer fill the stage. The desktop
    /// variant stays near the bottom of the screen to keep other apps usable.
    func visualizerFrame(controls: Bool) -> CGRect {
        if overlay {
            let side = min(bounds.height * 0.45, 260 * scale)
            return CGRect(x: text.midX - side / 2, y: text.minY, width: side, height: side)
        }
        if visualizerOnly {
            let side = min(bounds.width, bounds.height)
            return CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        }
        let side = min(bounds.width * 0.95, bounds.height - (controls ? 114 : 0))
        let center = bounds.midY + (controls ? 21 : 0)
        return CGRect(x: bounds.midX - side / 2, y: center - side / 2, width: side, height: side)
    }

    func progress(at seconds: Double, duration: Double) -> CGRect {
        var fill = timeline
        fill.size.width *= min(1, max(0, seconds / max(1, duration)))
        return fill
    }

    var albumBounds: CGRect {
        if overlay {
            return CGRect(x: 0, y: art.minY - 35, width: text.minX, height: art.height + 70)
        }
        return CGRect(
            x: art.minX - 42, y: art.minY - 145 * scale,
            width: art.width + 84, height: art.height + 145 * scale + 42)
    }
}
