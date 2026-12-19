import Cocoa

enum Backdrop: String, CaseIterable {
    case artwork = "Album artwork"
    case ambient = "Blurred artwork"
    case black = "Black"

    /// Fill without stretching the cover. The canvas clips any excess.
    static func aspectFill(_ size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return bounds }
        let scale = max(bounds.width / size.width, bounds.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }
}

extension Frame {
    /// Resolve the solo view without overwriting the user's listening layout.
    mutating func configurePresentation(orb: Orb, lyrics: Typography, artwork: Bool, visualizerOnly: Bool) {
        self.visualizerOnly = visualizerOnly
        self.orb = visualizerOnly && orb == .off ? .ferro : orb
        self.lyrics = visualizerOnly ? .off : lyrics
        showArtwork = artwork && !visualizerOnly
    }
}

extension Stage {
    func backdrop(_ c: CGContext, _ bounds: CGRect, mode: Backdrop) {
        c.saveGState()
        defer { c.restoreGState() }
        c.clip(to: bounds)
        c.setFillColor((mode == .black ? Color.black : rgb(0x0e0918)).cgColor)
        c.fill(bounds)
        if mode == .black { return }
        let sharp = mode == .artwork
        let image = sharp ? sleeve.cover : sleeve.backdrop
        let size = CGSize(width: image.width, height: image.height)
        c.setAlpha(sharp ? 0.68 : 0.39)
        c.interpolationQuality = sharp ? .high : .medium
        c.draw(image, in: Backdrop.aspectFill(size, in: bounds))
        c.setAlpha(1)
        let shade = rgb(0x08050e)
        c.drawLinearGradient(
            gradient(
                [
                    shade.withAlphaComponent(sharp ? 0.43 : 0.15),
                    shade.withAlphaComponent(sharp ? 0.29 : 0.42),
                    shade.withAlphaComponent(0.76),
                ], [0, 0.44, 1]),
            start: CGPoint(x: bounds.midX, y: bounds.maxY), end: CGPoint(x: bounds.midX, y: bounds.minY),
            options: [])
    }
}
