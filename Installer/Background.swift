import Cocoa

// Finder draws the actual icons and filenames. Coordinates match layout.py.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let width = 680, height = 486

func paint(_ c: CGContext) {
    let ink = NSColor(srgbRed: 0.10, green: 0.07, blue: 0.18, alpha: 1)
    let paper = NSColor(srgbRed: 0.975, green: 0.97, blue: 0.99, alpha: 1)
    let plum = NSColor(srgbRed: 0.36, green: 0.20, blue: 0.72, alpha: 1)
    let canvas = CGRect(x: 0, y: 0, width: width, height: height)
    c.setFillColor(paper.cgColor)
    c.fill(canvas)
    let colors = [
        NSColor(srgbRed: 0.84, green: 0.81, blue: 1, alpha: 1).cgColor,
        NSColor(srgbRed: 0.95, green: 0.89, blue: 0.98, alpha: 1).cgColor,
        NSColor(srgbRed: 1, green: 0.88, blue: 0.80, alpha: 1).cgColor,
    ]
    c.saveGState()
    c.clip(to: CGRect(x: 0, y: height - 260, width: width, height: 260))
    c.drawLinearGradient(
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!,
        start: CGPoint(x: 0, y: 226), end: CGPoint(x: 680, y: 486), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Echo the launch wave at the margins, clear of Finder's icon labels.
    for i in 0..<20 {
        for edge in [0.0, 680.0] {
            for x in 0...96 {
                let distance = Double(x) / 96
                let y = 329 + (1 - distance) * (1 - distance) * 76 * sin(5 * distance + 0.135 * Double(i))
                let point = CGPoint(x: edge == 0 ? Double(x) : edge - Double(x), y: y)
                if x == 0 { c.move(to: point) } else { c.addLine(to: point) }
            }
        }
        c.setStrokeColor(plum.withAlphaComponent(0.22).cgColor)
        c.setLineWidth(0.65)
        c.strokePath()
    }
    c.restoreGState()

    func label(_ text: String, y: Double, size: Double, color: NSColor, weight: NSFont.Weight) {
        let label = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
        ])
        label.draw(at: CGPoint(x: canvas.midX - label.size().width / 2, y: canvas.height - y - label.size().height / 2))
    }
    label("Drag Sorivalo to Applications", y: 48, size: 29, color: ink, weight: .bold)
    label("Then open Sorivalo from your Applications folder.", y: 80, size: 15, color: ink, weight: .regular)
    c.setStrokeColor(plum.cgColor)
    c.setLineWidth(5)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.move(to: CGPoint(x: 275, y: 329))
    c.addLine(to: CGPoint(x: 405, y: 329))
    c.move(to: CGPoint(x: 386, y: 348))
    c.addLine(to: CGPoint(x: 405, y: 329))
    c.addLine(to: CGPoint(x: 386, y: 310))
    c.strokePath()
    label("Optional extras", y: 293, size: 18, color: ink, weight: .semibold)
}

for density in [1, 2] {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width * density, pixelsHigh: height * density,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = graphics
    graphics.cgContext.scaleBy(x: CGFloat(density), y: CGFloat(density))
    paint(graphics.cgContext)
    NSGraphicsContext.current = nil
    rep.size = NSSize(width: width, height: height)
    try rep.tiffRepresentation(using: .lzw, factor: 0)!.write(
        to: destination.appendingPathComponent("installer-\(density).tiff"))
}
