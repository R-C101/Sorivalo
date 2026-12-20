import Cocoa

// One backing store per independent piece of the composition. A bass hit should
// never resample the album art, lay out status text, or redraw a Retina screen.
private final class PaintLayer: CALayer {
    private var painter: ((CGContext) -> Void)?

    func paint(_ rect: CGRect, at scale: CGFloat, _ block: @escaping (CGContext) -> Void) {
        if frame != rect { frame = rect }
        if contentsScale != scale { contentsScale = scale }
        painter = block
        setNeedsDisplay()
    }

    func setTexture(_ texture: CGImage?) {
        painter = nil
        contents = texture
    }

    func hide(_ hidden: Bool) {
        guard isHidden != hidden else { return }
        isHidden = hidden
        if hidden { setTexture(nil) }
    }

    override func draw(in context: CGContext) {
        guard let painter else { return }
        context.saveGState()
        context.translateBy(x: -frame.minX, y: -frame.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        painter(context)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }
}

extension CALayer {
    fileprivate func dissolve(_ duration: Double) {
        let transition = CATransition()
        transition.type = .fade
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        transition.duration = duration
        add(transition, forKey: "change")
    }
}

private final class LayerHost: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class Canvas: NSView {
    var openAudio: (([URL]) -> Void)?

    private func files(_ sender: NSDraggingInfo) -> [URL] {
        let urls =
            sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter(LocalMetadata.accepts)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender).isEmpty ? [] : .copy
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        guard let openAudio, !urls.isEmpty else { return false }
        openAudio(urls)
        return true
    }

    let stage = Stage()
    var overlay = false { didSet { needsLayout = true } }
    var controls = true { didSet { needsLayout = true } }

    // Host layers in a dedicated view so AppKit retains full ownership of its
    // sibling controls, including their accessibility and focus rings.
    private let surface = LayerHost()
    private let typography = LayerHost()
    private let orb = OrbView(frame: .zero)
    private let backdrop = PaintLayer()
    private let lighting = PaintLayer()
    private var strips: [(layer: PaintLayer, rect: CGRect)] = []
    private let album = PaintLayer()
    private let progress = CALayer()
    private let clock = PaintLayer()
    private let lyric = PaintLayer()
    private let header = PaintLayer()
    private var previousLayout: StageLayout?
    private var previousFrame: Frame?
    private var lastPalette: UUID?
    private var lastCover: CGImage?
    private var lastScale: CGFloat = 0
    private let halos = EdgeHalos()
    private var lastLightTime = 0.0
    private var lastLyricTime = 0.0
    private var lastLightFrame: Frame?
    private var smoothed = Bands.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for host in [surface, typography] {
            host.layer = CALayer()
            host.wantsLayer = true
            addSubview(host)
        }
        addSubview(orb, positioned: .below, relativeTo: typography)
        // Blend halo sprites directly. Group opacity would allocate a separate
        // full-window render pass whenever brightness is below 100%.
        lighting.allowsGroupOpacity = false
        lighting.masksToBounds = true
        for layer in [backdrop, lighting] { surface.layer?.addSublayer(layer) }
        for layer in [album, progress, clock, lyric, header] { typography.layer?.addSublayer(layer) }
    }

    /// The inactive window stays allocated for quick switching. Clear its
    /// frozen frames and backing stores, keeping only the shared current sleeve.
    func suspend() {
        guard previousFrame != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        orb.suspend()
        clearLights()
        stage.rim = nil
        for layer in [backdrop, lighting, album, clock, lyric, header] {
            layer.removeAllAnimations()
            layer.setTexture(nil)
        }
        lastCover = nil
        previousFrame = nil
        lastLightFrame = nil
        previousLayout = nil
    }

    var safeBottom: CGFloat {
        guard overlay, let screen = window?.screen else { return 0 }
        return screen.visibleFrame.minY - screen.frame.minY
    }

    required init?(coder: NSCoder) { fatalError("Canvas is created programmatically") }

    override func layout() {
        super.layout()
        surface.frame = bounds
        typography.frame = bounds
        if let previousFrame { present(previousFrame) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    func present(_ f: Frame) {
        guard !bounds.isEmpty, let window else { return }
        let layout = StageLayout(bounds, frame: f, overlay: overlay, controls: controls, safeBottom: safeBottom)
        let scale = window.backingScaleFactor
        let old = previousFrame
        let resize = previousLayout != layout || lastScale != scale || old?.resolution != f.resolution
        let coverChanged = lastCover !== stage.sleeve.cover
        let artChanged = coverChanged || lastPalette != stage.sleeve.colors.id
        let trackChanged = old?.track != f.track
        let animate = !f.reduced && old != nil && !inLiveResize
        let stage = self.stage
        let now = CACurrentMediaTime()
        defer {
            previousLayout = layout
            previousFrame = f
            lastScale = scale
            lastCover = stage.sleeve.cover
            lastPalette = stage.sleeve.colors.id
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let backgroundChanged = old?.background != f.background
        if resize || coverChanged || backgroundChanged {
            backdrop.hide(overlay)
            if !overlay {
                if animate && (coverChanged || backgroundChanged) { backdrop.dissolve(0.32) }
                let resolution =
                    f.background == .artwork
                    ? min(scale, CGFloat(f.resolution.coverLimit) / max(bounds.width, bounds.height))
                    : min(1, 384 / bounds.height)
                backdrop.paint(bounds, at: resolution) { [mode = f.background] in
                    stage.backdrop($0, layout.bounds, mode: mode)
                }
            }
        }
        if animate && artChanged { lighting.dissolve(0.32) }
        updateLighting(layout, frame: f, refresh: resize || artChanged, animate: animate, now: now)
        let orbChanged = old?.orb != f.orb
        if f.orb != .off && (resize || orbChanged || old?.lyrics != f.lyrics) {
            let art = f.showArtwork ? layout.art : layout.visualizerFrame(controls: controls)
            if !art.isEmpty { orb.frame = art.integral }
            orb.alphaValue = (!f.showArtwork && f.lyrics != .off) ? 0.54 : 1
        }
        orb.update(f, sleeve: stage.sleeve)
        if resize || artChanged || trackChanged || orbChanged {
            album.hide(!f.showArtwork)
            if f.showArtwork {
                if animate && (artChanged || trackChanged) { album.dissolve(0.2) }
                album.paint(layout.albumBounds, at: scale) { stage.album($0, f, layout) }
            }
            progress.isHidden = layout.timeline.isEmpty
            progress.backgroundColor = stage.sleeve.hot.cgColor
            clock.hide(layout.timeline.isEmpty)
        }
        if !layout.timeline.isEmpty {
            var fill = layout.progress(at: f.position, duration: f.track.duration)
            // Only move the playhead when it advances a physical pixel.
            fill.size.width = (fill.width * scale).rounded() / scale
            if progress.frame != fill { progress.frame = fill }
            if resize || trackChanged || old?.position.rounded(.down) != f.position.rounded(.down) {
                let clockRect = CGRect(
                    x: layout.clock.minX, y: layout.clock.midY - 14 * layout.scale,
                    width: layout.clock.width / 2, height: 28 * layout.scale)
                clock.paint(clockRect, at: scale) { _ in stage.elapsed(f, layout) }
            }
        }
        if resize || old?.source != f.source || old?.status != f.status {
            header.hide(layout.header.isEmpty)
            if !header.isHidden { header.paint(layout.header, at: scale) { _ in stage.header(f, layout) } }
        }

        if old?.visualizerOnly != f.visualizerOnly { lyric.hide(f.visualizerOnly) }
        if f.visualizerOnly { return }
        let modeChanged = old?.lyrics != f.lyrics || old?.estimateWords != f.estimateWords
            || (f.lyrics.hasWordLine && old?.showWordLine != f.showWordLine)
            || (f.lyrics.usesWordMotion && old?.wordMotion != f.wordMotion)
        let newMessage = old?.message != f.message
        let cue = f.visualCue
        let oldCue = old?.visualCue
        let cueChanged = oldCue != cue
        let releaseChanged =
            cue.map {
                let ended = f.position + f.offset >= $0.end
                return ended != ((old?.position ?? 0) + (old?.offset ?? 0) >= $0.end)
            } ?? false
        let redraw =
            resize || trackChanged || modeChanged || newMessage || cueChanged || releaseChanged
            || old?.offset != f.offset || old?.reduced != f.reduced || artChanged
            || old?.lightweight != f.lightweight

        if !redraw {
            guard let cue, let old, f.message.isEmpty, f.lyrics != .off, !f.reduced,
                f.animates(cue, since: old),
                !f.lightweight || now - lastLyricTime >= 0.023
            else { return }
        }
        lastLyricTime = now
        if animate {
            if modeChanged || newMessage || trackChanged {
                lyric.dissolve(0.19)
            } else if cueChanged {
                switch f.lyrics {
                case .echo, .stamp, .curl: lyric.dissolve(0.09)
                default: break
                }
            }
        }
        let rect = layout.text.insetBy(dx: -18, dy: -30)
        // Bound temporary bitmap work on large Retina and external displays.
        let resolution = f.resolution.lyricScale(width: rect.width, backing: scale)
        lyric.paint(rect, at: resolution) { c in
            stage.lyrics(c, f, layout.text, scale: layout.lyricScale, overlay: layout.overlay)
        }
    }

    private func clearLights() {
        halos.remove()
        for strip in strips { strip.layer.removeFromSuperlayer() }
        strips.removeAll(keepingCapacity: true)
    }

    private func updateLighting(
        _ layout: StageLayout, frame f: Frame, refresh: Bool,
        animate: Bool, now: Double
    ) {
        let old = lastLightFrame
        let change = old?.light != f.light
        let stage = self.stage
        let reset = refresh || change || f.reduced != old?.reduced || f.lightweight != old?.lightweight
        if change && animate { lighting.dissolve(0.24) }
        if reset {
            clearLights()
            if f.light != .pulse && f.light != .steady { stage.rim = nil }
            lighting.frame = bounds
            lighting.opacity = 1
            lighting.setTexture(nil)
        }
        let delta = now - lastLightTime
        if !reset && old?.brightness == f.brightness {
            guard !f.reduced, !f.lightweight || delta >= 0.023 else { return }
            switch f.light {
            case .steady, .off: return
            case .pulse, .corners:
                guard f.pulse != old?.pulse else { return }
            case .orbit:
                guard f.position != old?.position || f.pulse != old?.pulse else { return }
            case .bars, .strips, .meter:
                guard f.bands != old?.bands || smoothed != f.bands else { return }
            case .stars, .wave, .glass, .coastline:
                guard f.position != old?.position || f.bands != old?.bands || f.pulse != old?.pulse
                else { return }
            }
        }
        lastLightFrame = f
        lastLightTime = now
        switch f.light {
        case .off: break
        case .pulse, .steady:
            if reset {
                // The pulse texture is a soft radial falloff. Reuse it through
                // live resize instead of drawing a display-sized image per frame.
                let quality = f.resolution
                let height =
                    quality == .native ? 1080 : quality == .high ? 720 : quality == .balanced ? 480 : 300
                lighting.setTexture(stage.edgeTexture(aspect: bounds.width / bounds.height, height: height))
            }
            let alpha = Float((f.edgeOpacity(overlay: overlay) * 255).rounded() / 255)
            if lighting.opacity != alpha { lighting.opacity = alpha }
        case .orbit, .corners:
            if reset { halos.install(on: lighting, frame: f, sleeve: stage.sleeve) }
            if lighting.opacity != Float(f.brightness) { lighting.opacity = Float(f.brightness) }
            halos.update(in: bounds, frame: f)
        default:
            if reset { smoothed = f.bands }
            // Ease across FFT windows without delaying the first attack.
            let attack = Float(1 - exp(-delta / 0.024))
            let release = Float(1 - exp(-delta / 0.074))
            for i in 0..<32 {
                let difference = f.bands[i] - smoothed[i]
                if abs(difference) < 0.005 {
                    smoothed[i] = f.bands[i]
                } else {
                    smoothed[i] += difference * (difference > 0 ? attack : release)
                }
            }
            var current = f
            current.bands = smoothed
            let controls = self.controls
            if reset {
                for region in f.light.paintRegions(in: bounds) {
                    let layer = PaintLayer()
                    lighting.addSublayer(layer)
                    strips.append((layer, region))
                }
            }
            let resolution = f.resolution.edgeScale(in: bounds, backing: window?.backingScaleFactor ?? 1)
            for strip in strips {
                strip.layer.paint(strip.rect, at: resolution) { c in
                    stage.lighting(c, layout.bounds, current, overlay: layout.overlay, controls: controls)
                }
            }
        }
    }
}

extension Frame {
    /// Between cue boundaries many styles become static after their entrance.
    /// Audio changes alone should not invalidate a held word or an untimed line.
    fileprivate func animates(_ cue: Cue, since old: Frame) -> Bool {
        guard old.position != position || (lyrics == .sky && old.pulse != pulse) else { return false }
        let age = min(position, old.position) + offset - cue.start
        let remaining = cue.end - max(position, old.position) - offset
        switch lyrics {
        case .sky, .vinyl, .chimes: return true
        case .off: return false
        case .type: return age < 0.36 || (!cue.lineOnly && age < (cue.end - cue.start) * 0.65)
        case .karaoke: return age < 0.36 || (!cue.lineOnly && remaining > 0)
        case .paper, .lines, .messages, .roll, .focus, .departure: return age < 0.36
        case .words, .drift, .echo:
            return (!cue.lineOnly || lyrics == .echo) && age < 0.30
        case .curl: return !cue.lineOnly && age < 0.30
        case .stamp, .stack: return age < 0.30
        }
    }
}
