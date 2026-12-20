import Cocoa

let demo = Score.lrc(
    """
    [00:00.00]We drift into the evening
    [00:03.50]Chasing the last light
    [00:06.00]Watch the horizon bloom
    [00:08.50]Under a copper sky
    [00:11.00]Signals across the water
    [00:14.00]Meet me where the sun goes
    [00:17.50]Into the afterglow
    """, duration: 20)

func timestamp(_ t: Double) -> String {
    let seconds = Int(max(0, min(t, 86400)))
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}

struct Frame {
    var track = Track.sample
    var score = demo
    var position = 0.0
    var pulse = 0.5
    var offset = 0.0
    var message = ""
    var source = "Silent preview"
    var status = "Simulated beats"
    var reduced = false
    var lightweight = true
    var resolution: RenderResolution = .high
    var estimateWords = false
    var showArtwork = true
    var visualizerOnly = false
    var background: Backdrop = .artwork
    var orb: Orb = .off
    var showWordLine = true
    var wordMotion: WordMotion = .shuffle
    var lyrics: Typography = .words
    var light: Lighting = .pulse
    var brightness: Double = 1
    var bands = Bands.zero
    var coastline = Coastline()
    var cue: Cue? { score.cue(at: position + offset) }
}

final class Stage: NSObject {
    private static let preview = Sleeve(Artwork.landscape)
    var sleeve = Stage.preview {
        didSet {
            guard sleeve.cover !== oldValue.cover || sleeve.colors.id != oldValue.colors.id else { return }
            rim = nil
        }
    }
    var rim: CGImage?
    var aspect = 0.0
    private var styles: [String: NSFont] = [:]

    func font(_ size: CGFloat, _ name: String = "AvenirNext-DemiBold") -> NSFont {
        let key = name + String(describing: size)
        if let font = styles[key] { return font }
        let f = NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: .bold)
        if styles.count > 150 { styles.removeAll() }
        styles[key] = f
        return f
    }

    func label(
        _ text: String, _ rect: CGRect, _ size: CGFloat, _ color: Color = .white,
        _ name: String = "AvenirNext-DemiBold", align: NSTextAlignment = .left, scale: Bool = false
    ) {
        guard !text.isEmpty, rect.width > 0 else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        var f = font(size, name)
        if scale {
            let w = (text as NSString).size(withAttributes: [.font: f]).width
            if w > rect.width { f = font(max(15, size * rect.width / (w + 2)), name) }
        }
        let string = NSAttributedString(
            string: text, attributes: [.foregroundColor: color, .font: f, .paragraphStyle: style])
        let height = ceil(string.size().height)
        string.draw(in: CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height + 1))
    }

    func cover(_ c: CGContext, rect: CGRect) {
        c.saveGState()
        let mask = CGPath(
            roundedRect: rect, cornerWidth: rect.width * 0.045, cornerHeight: rect.width * 0.045, transform: nil
        )
        c.setShadow(
            offset: CGSize(width: 0, height: -10), blur: 25, color: Color.black.withAlphaComponent(0.35).cgColor
        )
        c.addPath(mask)
        c.setFillColor(Color.black.cgColor)
        c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.addPath(mask)
        c.clip()
        c.draw(sleeve.cover, in: rect)
        c.restoreGState()
    }

    func render(
        _ c: CGContext, _ bounds: CGRect, _ f: Frame, overlay: Bool,
        controls: Bool, safeBottom: Double = 0
    ) {
        guard !bounds.isEmpty else { return }
        let layout = StageLayout(bounds, frame: f, overlay: overlay, controls: controls, safeBottom: safeBottom)
        c.clear(bounds)
        if !overlay { backdrop(c, bounds, mode: f.background) }
        lighting(c, bounds, f, overlay: overlay, controls: controls)
        if f.orb != .off {
            c.saveGState()
            let field = layout.field(for: f, controls: controls)
            if !overlay && !f.showArtwork && f.lyrics != .off { c.setAlpha(0.54) }
            OrbView.drawFallback(c, in: field.rect, frame: f, sleeve: sleeve, subject: field.subject)
            c.restoreGState()
        }
        if f.showArtwork { album(c, f, layout) }
        if !layout.timeline.isEmpty {
            c.setFillColor(sleeve.hot.cgColor)
            c.fill(layout.progress(at: f.position, duration: f.track.duration))
            elapsed(f, layout)
        }
        if !f.visualizerOnly { lyrics(c, f, layout.text, scale: layout.lyricScale, overlay: overlay) }
        if !layout.header.isEmpty { header(f, layout) }
    }

    func album(_ c: CGContext, _ f: Frame, _ layout: StageLayout) {
        let art = layout.art
        let s = layout.scale
        let sub = Color.white.withAlphaComponent(0.76)
        c.saveGState()
        defer { c.restoreGState() }
        if layout.overlay || f.orb == .off { cover(c, rect: art) }
        if layout.overlay {
            c.setShadow(offset: CGSize(width: 0, height: -2), blur: 7, color: Color.black.cgColor)
            let x = art.maxX + 13 * s
            let width = max(0, layout.text.minX - x - 12 * s)
            label(
                f.track.name, CGRect(x: x, y: art.midY + 11 * s, width: width, height: 0), 17 * s, .white,
                "AvenirNext-Bold")
            label(f.track.artist, CGRect(x: x, y: art.midY - 11 * s, width: width, height: 0), 14 * s)
            return
        }
        label(
            f.track.name, CGRect(x: art.minX, y: art.minY - 38 * s, width: art.width, height: 0), 29 * s,
            .white, "AvenirNext-Bold")
        label(
            f.track.artist, CGRect(x: art.minX, y: art.minY - 69 * s, width: art.width, height: 0), 19 * s, sub,
            "AvenirNext-Medium")
        c.setFillColor(Color.white.withAlphaComponent(0.20).cgColor)
        c.fill(layout.timeline)
        label(timestamp(f.track.duration), layout.clock, 14 * s, sub, align: .right)
    }

    func elapsed(_ f: Frame, _ layout: StageLayout) {
        label(timestamp(f.position), layout.clock, 14 * layout.scale, Color.white.withAlphaComponent(0.76))
    }

    func header(_ f: Frame, _ layout: StageLayout) {
        let w = layout.header.width
        let y = layout.header.midY
        let size = max(12, 14 * layout.scale)
        let sub = Color.white.withAlphaComponent(0.76)
        label(f.source, CGRect(x: w * 0.093, y: y, width: w * 0.255, height: 0), size, sub)
        label(f.status, CGRect(x: w * 0.36, y: y, width: w * 0.55, height: 0), size, sub, align: .right)
    }
}

func exportSample(to path: String, overlay: Bool, width: Int, height: Int) {
    let stage = Stage()
    var f = Frame()
    f.estimateWords = true
    f.orb = .ferro
    f.light = .coastline
    for i in 0...150 {
        f.position = Double(i) / 20
        f.pulse = exp(-7 * f.position.truncatingRemainder(dividingBy: 0.5))
        f.updateBands(nil)
        f.coastline.record(time: f.position, bands: f.bands, pulse: f.pulse)
    }
    f.position = 7.52
    f.status = "Preview lyrics   ·   Simulated beats"
    let sample = bitmap(width, height) { c in
        stage.render(
            c, CGRect(x: 0, y: 0, width: width, height: height), f, overlay: overlay, controls: !overlay)
    }
    try! NSBitmapImageRep(cgImage: sample).representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path))
}

func styleSheet() throws {
    let modes = Typography.allCases.filter { $0 != .off }
    let effects = Lighting.allCases.filter { $0 != .off }
    let stage = Stage()
    let extras = Orb.allCases.filter { $0 != .off }
    let rows = (modes.count + extras.count + 2) / 3
    let sample = bitmap(1560, rows * 355) { c in
        c.setFillColor(rgb(0x110d17).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: 1560, height: rows * 355))
        for i in 0..<(modes.count + extras.count) {
            let mode = modes.indices.contains(i) ? modes[i] : Typography.off
            var f = Frame()
            f.estimateWords = true
            f.lyrics = mode
            f.light = effects[(i + 8) % effects.count]
            f.position = mode == .sky ? 8.3 : 7.42
            if mode == .paper {
                f.light = .coastline
                for n in 0...163 {
                    f.position = Double(n) / 20
                    f.pulse = exp(-7 * f.position.truncatingRemainder(dividingBy: 0.4))
                    f.updateBands(nil)
                    f.coastline.record(time: f.position, bands: f.bands, pulse: f.pulse)
                }
            } else if mode == .off {
                f.orb = extras[i - modes.count]
                f.configurePresentation(orb: f.orb, lyrics: .off, artwork: false, visualizerOnly: true)
                f.background = .black
                f.light = .off
            }
            f.updateBands(nil)
            c.saveGState()
            c.translateBy(x: CGFloat(i % 3) * 520 + 10, y: CGFloat(rows - 1 - i / 3) * 355 + 48)
            stage.label(
                mode == .off ? f.orb.rawValue : mode.rawValue + "   /   " + f.light.rawValue,
                CGRect(x: 0, y: -22, width: 500, height: 0), 17)
            c.scaleBy(x: 0.455, y: 0.455)
            let bounds = CGRect(x: 0, y: 0, width: 1100, height: 650)
            c.clip(to: bounds)
            stage.render(c, bounds, f, overlay: false, controls: false)
            c.restoreGState()
        }
    }
    try NSBitmapImageRep(cgImage: sample).representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "Styles.png"))
}
