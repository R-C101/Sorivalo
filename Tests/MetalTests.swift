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
    let side = 640
    let renderer = try OrbRenderer(device)
    let sleeve = Sleeve(Artwork.landscape)
    let pass = MTLRenderPassDescriptor()
    func target(_ format: MTLPixelFormat) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: side, height: side, mipmapped: false)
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
    let size = side * side * 4
    let output = device.makeBuffer(length: size, options: .storageModeShared)!
    func render(_ orb: Orb, _ level: Double) -> Data {
        var frame = Frame()
        frame.orb = orb
        frame.position = 4.35
        frame.pulse = level
        frame.bands = Bands(repeating: Float(level))
        var input = OrbInput(frame, sleeve: sleeve)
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
        renderer.encode(input, width: side, into: encoder)
        encoder.endEncoding()
        let copy = command.makeBlitCommandEncoder()!
        copy.copy(
            from: image, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
            sourceSize: MTLSize(width: side, height: side, depth: 1), to: output,
            destinationOffset: 0, destinationBytesPerRow: 4 * side, destinationBytesPerImage: size)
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
        expect(lit > side * side / 100 && quiet != loud, "\(orb.rawValue) draws visible, audio-reactive pixels")
        if orb == .lathe || orb == .tesla {
            let pixels = CGImage(
                width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 4 * side, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: [
                    .byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue),
                ],
                provider: CGDataProvider(data: loud as CFData)!, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent)!
            try NSBitmapImageRep(cgImage: pixels).representation(using: .png, properties: [:])!.write(
                to: URL(fileURLWithPath: ".build/\(orb).png"))
        }
    }
}
