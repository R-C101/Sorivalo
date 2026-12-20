import Cocoa
import Metal

/// Exercise exactly the same pipeline, uniforms, mesh and shaders as OrbView,
/// using two fixed sound levels at one instant and no window or audio device.
@MainActor
func testMetal() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
        print("SKIP  No Metal device")
        return
    }
    let width = 960
    let height = 540
    let renderer = try OrbRenderer(device)
    let sleeve = Sleeve(Artwork.landscape)
    let pass = MTLRenderPassDescriptor()
    func target(_ format: MTLPixelFormat) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = .renderTarget
        return device.makeTexture(descriptor: descriptor)!
    }
    let image = target(.bgra8Unorm)
    pass.colorAttachments[0].texture = image
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = target(.depth32Float)
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    let size = width * height * 4
    let output = device.makeBuffer(length: size, options: .storageModeShared)!
    func render(_ orb: Orb, _ level: Double, time: Double = 4.35, reduced: Bool = false) -> Data {
        var frame = Frame()
        frame.orb = orb
        frame.position = time
        frame.reduced = reduced
        frame.pulse = level
        frame.bands = Bands(repeating: Float(level))
        var input = OrbInput(frame, sleeve: sleeve)
        let field = SceneField(CGRect(x: 0, y: 0, width: width, height: height))
        input.viewport = field.viewport
        if orb == .lathe {
            var history = LatheHistory()
            for n in 0...34 {
                let value = Float(level * (0.5 + 0.42 * sin(0.57 * Double(n))))
                input.scene.w = history.record(frame.track, at: Double(n) / 8, strength: value)
            }
            input.spectrum = history.grooves
        }
        let command = queue.makeCommandBuffer()!
        let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
        let open = orb == .tesla || orb == .lava
        if !open {
            encoder.setViewport(
                MTLViewport(
                    originX: Double(width - height) / 2, originY: 0,
                    width: Double(height), height: Double(height), znear: 0, zfar: 1))
            input.viewport = SIMD4(0, 0, 1, 1)
        }
        renderer.encode(input, width: open ? width : height, into: encoder)
        encoder.endEncoding()
        let copy = command.makeBlitCommandEncoder()!
        copy.copy(
            from: image, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
            sourceSize: MTLSize(width: width, height: height, depth: 1), to: output,
            destinationOffset: 0, destinationBytesPerRow: 4 * width, destinationBytesPerImage: size)
        copy.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        expect(command.status == .completed, "render \(orb.rawValue) into a texture")
        return Data(bytes: output.contents(), count: size)
    }
    for orb in Orb.allCases where orb != .off {
        let quiet = render(orb, 0.1)
        let loud = render(orb, 0.84)
        let lit = stride(from: 3, to: size, by: 4).filter { loud[$0] > 10 }.count
        expect(
            lit > width * height / 100 && quiet != loud, "\(orb.rawValue) draws visible, audio-reactive pixels")
        if orb == .tesla || orb == .lava {
            let later = render(orb, 0.84, time: 5.11)
            expect(later != loud, "animate at a steady volume")
            let still = render(orb, 0.1, reduced: true)
            expect(still == render(orb, 0.84, time: 9, reduced: true), "respect Reduce Motion")
            try save(loud, name: orb.rawValue)
            try save(quiet, name: orb.rawValue + "-quiet")
            try save(later, name: orb.rawValue + "-later")
            if orb == .tesla {
                let edges = [
                    (0..<width).map { $0 }, (0..<width).map { width * (height - 1) + $0 },
                    (0..<height).map { $0 * width }, (0..<height).map { $0 * width + width - 1 },
                ]
                for edge in edges {
                    expect(edge.contains { loud[4 * $0 + 3] > 160 }, "discharges reach window edge")
                    expect(!edge.contains { quiet[4 * $0 + 3] > 160 }, "discharges retract in quiet passage")
                }
            }
        }
    }

    if CommandLine.arguments.contains("--scene-frames") {
        for scene in [Orb.tesla, .lava] {
            for i in 0..<120 {
                try autoreleasepool {
                    let time = Double(i) / 30
                    let level = 0.16 + 0.78 * exp(-6 * time.truncatingRemainder(dividingBy: 0.5))
                    try save(render(scene, level, time: time + 4.35), name: "\(scene)-\(i)")
                }
            }
        }
    }

    func save(_ data: Data, name: String) throws {
        let pixels = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 4 * width, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: [
                .byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue),
            ],
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent)!
        let composite = bitmap(width, height) { c in
            c.setFillColor(rgb(0x0e0918).cgColor)
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            c.fill(rect)
            c.draw(pixels, in: rect)
        }
        try NSBitmapImageRep(cgImage: composite).representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: ".build/\(name).png"))
    }
}
