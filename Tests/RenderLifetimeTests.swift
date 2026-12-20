import Cocoa

/// Keep the window offscreen. Use an unchanged, paused frame so a stale
/// cache key would prevent the compositor from rebuilding after suspension.
@MainActor
func testRenderLifetime() {
    _ = NSApplication.shared
    let rect = NSRect(x: 0, y: 0, width: 880, height: 540)
    let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let canvas = Canvas(frame: rect)
    window.contentView = canvas
    weak var title: LaunchTitle?
    autoreleasepool {
        title = LaunchTitle.present(over: canvas, style: .silent, reduced: true)
        expect(title != nil && title?.superview === canvas, "launch title covers the player")
        title?.dismiss()
        expect(title?.superview == nil, "dismissal uncovers the player immediately")
    }
    expect(title == nil, "dismissing the title releases its display link")
    expect(LaunchTitle.present(over: canvas, style: .off, reduced: false) == nil, "disabled launch skips title")
    let orb = canvas.subviews.first { $0 is OrbView }
    var frame = Frame()
    frame.resolution = .economy
    frame.reduced = true
    frame.orb = .ferro
    frame.light = .pulse
    canvas.present(frame)
    expect(canvas.stage.rim != nil && orb?.isHidden == false, "active canvas creates pulse and orb")
    canvas.suspend()
    canvas.suspend()
    canvas.needsLayout = true
    canvas.layoutSubtreeIfNeeded()
    expect(canvas.stage.rim == nil && orb?.isHidden == true, "inactive canvas stays empty through layout")
    canvas.present(frame)
    expect(canvas.stage.rim != nil && orb?.isHidden == false, "same paused frame rebuilds after suspension")
    for scene in [Orb.tesla, .lava] {
        frame.orb = scene
        canvas.present(frame)
        expect(orb?.frame == rect, "open scenes fill window even with album details")
        frame.showArtwork = false
        canvas.present(frame)
        expect(orb?.frame == rect, "open scenes fill window behind lyrics")
        frame.showArtwork = true
    }
    frame.orb = .off
    frame.light = .bars
    canvas.present(frame)
    expect(canvas.stage.rim == nil && orb?.isHidden == true, "disabling 3D and Pulse retires their resources")
    testCoverReplacement(canvas)
}

/// The provider owns a token until the final CGImage reference is gone.
/// Count live images directly instead of relying on the allocator returning
/// deallocated memory to the OS immediately.
private final class CoverToken {
    final class Reference {
        weak var token: CoverToken?
        init(_ token: CoverToken) { self.token = token }
    }

    func image() -> CGImage {
        let side = 512
        let count = side * side * 4
        let pixels = UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 64)
        pixels.initializeMemory(as: UInt8.self, repeating: 192, count: count)
        let provider = CGDataProvider(
            dataInfo: Unmanaged.passRetained(self).toOpaque(),
            data: pixels, size: count
        ) { token, data, _ in
            UnsafeMutableRawPointer(mutating: data).deallocate()
            Unmanaged<CoverToken>.fromOpaque(token!).release()
        }!
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

@MainActor
private func testCoverReplacement(_ canvas: Canvas) {
    var frame = Frame()
    frame.reduced = true
    frame.light = .off
    let history = (0..<64).map { i in
        autoreleasepool {
            let token = CoverToken()
            canvas.stage.sleeve = Sleeve(token.image())
            frame.track = Track(name: "Track \(i)", artist: "", album: "", duration: 60)
            canvas.present(frame)
            if i.isMultiple(of: 8) { canvas.suspend() }
            return CoverToken.Reference(token)
        }
    }
    expect(history.filter { $0.token != nil }.count == 1, "64 cover replacements retain only the current image")
    canvas.suspend()
    canvas.stage.sleeve = Sleeve(Artwork.placeholder)
    expect(history.allSatisfy { $0.token == nil }, "suspended canvas releases the final replaced cover")
}
