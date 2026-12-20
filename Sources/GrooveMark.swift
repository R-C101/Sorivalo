import Cocoa

/// The Sway record groove, in the 96-point coordinates of the master SVG.
enum GrooveMark {
    private static let outline: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 91, y: 32))
        func curve(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int, _ x: Int, _ y: Int) {
            path.addCurve(
                to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1),
                control2: CGPoint(x: x2, y: y2))
        }
        curve(70, 25, 50, 23, 39, 28)
        curve(30, 32, 34, 37, 48, 37)
        curve(72, 37, 90, 41, 90, 57)
        curve(90, 76, 70, 92, 48, 92)
        curve(28, 92, 11, 81, 5, 64)
        curve(26, 71, 46, 73, 57, 68)
        curve(66, 64, 62, 59, 48, 59)
        curve(24, 59, 6, 55, 6, 39)
        curve(6, 20, 26, 4, 48, 4)
        curve(68, 4, 85, 15, 91, 32)
        path.closeSubpath()
        return path.copy()!
    }()

    static func draw(in context: CGContext, center: CGPoint, size: CGFloat) {
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: size / 96, y: -size / 96)
        context.translateBy(x: -48, y: -48)
        context.setFillColor(rgb(0xff9856).cgColor)
        context.addPath(outline)
        context.fillPath()
        context.restoreGState()
    }
}
