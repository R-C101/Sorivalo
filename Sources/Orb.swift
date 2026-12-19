import Cocoa
import MetalKit
import os

enum Orb: String, CaseIterable {
    case off = "Off"
    case ferro = "Ferrofluid"
    case retro = "Retro grid"
    case plasma = "Plasma"
    case lava = "Lava"
    case torus = "Trefoil"

    fileprivate var index: Float {
        switch self {
        case .off: return 0
        case .ferro: return 1
        case .retro: return 2
        case .plasma: return 3
        case .lava: return 4
        case .torus: return 5
        }
    }
}

/// This layout is shared with the MSL uniform buffer. Keeping each lane at
/// 16-byte alignment avoids relying on the packing of Swift Bool or CGFloat.
private struct OrbInput: Equatable {
    var scene: SIMD4<Float>
    var levels: SIMD4<Float>
    var warm: SIMD4<Float>
    var cool: SIMD4<Float>
    var spectrum: Bands = .zero

    init(_ frame: Frame, sleeve: Sleeve) {
        func band(_ range: Range<Int>) -> Float {
            if frame.reduced { return 0.25 }
            let sum = range.reduce(Float.zero) { $0 + frame.bands[$1] }
            return min(1, max(0, sum / Float(range.count)))
        }
        func color(_ input: NSColor) -> SIMD4<Float> {
            let c = input.usingColorSpace(.sRGB) ?? .white
            return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1)
        }
        scene = SIMD4(frame.orb.index, frame.reduced ? 0 : Float(frame.position), 0, 0)
        levels = SIMD4(frame.reduced ? 0.2 : Float(frame.pulse), band(0..<7), band(7..<19), band(19..<32))
        warm = color(sleeve.hot)
        cool = color(sleeve.cool)
        if frame.orb == .torus {
            spectrum = frame.reduced ? Bands(repeating: 0.25) : frame.bands
        }
    }
}

final class OrbView: NSView, MTKViewDelegate {
    private var metal: MTKView?
    private var renderer: OrbRenderer?
    private var input: OrbInput?
    private var started = false
    private var pixelLimit: CGFloat = 960
    private var fallback: (Frame, Sleeve)?
    private var lastUpdate = CACurrentMediaTime()

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ frame: Frame, sleeve: Sleeve) {
        guard frame.orb != .off else {
            if !isHidden {
                isHidden = true
                input = nil
                fallback = nil
            }
            return
        }
        let limit: CGFloat = frame.lightweight ? 576 : 960
        if pixelLimit != limit {
            pixelLimit = limit
            needsLayout = true
        }
        if isHidden { isHidden = false }
        let now = CACurrentMediaTime()
        let dt = min(1, max(0, now - lastUpdate))
        lastUpdate = now
        var next = OrbInput(frame, sleeve: sleeve)
        if let previous = input, !frame.reduced, previous.scene.x == next.scene.x {
            let amount = 1 - exp(-Float(dt) / 0.052)
            if frame.orb == .torus {
                for i in 0..<32 {
                    let diff = next.spectrum[i] - previous.spectrum[i]
                    if abs(diff) > 0.0001 {
                        next.spectrum[i] = previous.spectrum[i] + amount * diff
                    }
                }
            }
            let difference = next.levels - previous.levels
            next.levels = previous.levels + difference * amount
            // Fast attack keeps short percussion visible at 30 fps.
            if difference.x > 0 {
                next.levels.x = previous.levels.x + difference.x * (1 - exp(-Float(dt) / 0.016))
            }
            if abs(difference[0]) < 0.0001 && abs(difference[1]) < 0.0001 && abs(difference[2]) < 0.0001
                && abs(difference[3]) < 0.0001
            {
                next.levels = previous.levels
            }
        }
        guard input != next else { return }
        input = next
        if !started {
            started = true
            prepareRenderer()
        }
        if let metal {
            metal.needsDisplay = true
        } else {
            fallback = (frame, sleeve)
            needsDisplay = true
        }
    }

    private func prepareRenderer() {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try OrbRenderer(device)
                }.value
                guard let self else { return }
                let view = MTKView(frame: self.bounds, device: device)
                view.isPaused = true
                view.enableSetNeedsDisplay = true
                view.autoResizeDrawable = false
                view.colorPixelFormat = .bgra8Unorm
                view.depthStencilPixelFormat = .depth32Float
                view.clearColor = MTLClearColorMake(0, 0, 0, 0)
                view.wantsLayer = true
                view.layer?.isOpaque = false
                view.delegate = self
                self.renderer = result
                self.fallback = nil
                self.metal = view
                self.addSubview(view)
                self.needsDisplay = true
                self.needsLayout = true
            } catch {
                Logger(subsystem: "Rimlight", category: "Orb").error(
                    "Metal fallback: \(error.localizedDescription)")
            }
        }
    }

    override func layout() {
        super.layout()
        guard let metal, !bounds.isEmpty else { return }
        let side = min(bounds.width, bounds.height)
        metal.frame = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        let pixels = max(1, min(pixelLimit, ceil(side * (window?.backingScaleFactor ?? 1))))
        if metal.drawableSize.width != pixels || metal.drawableSize.height != pixels {
            metal.drawableSize = CGSize(width: pixels, height: pixels)
        }
        metal.needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(dirtyRect)
        if let (frame, sleeve) = fallback {
            Self.drawFallback(c, in: bounds, frame: frame, sleeve: sleeve)
        }
    }

    func draw(in view: MTKView) {
        guard let renderer, let input else { return }
        renderer.submit(input, to: view)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}

// Resources are immutable after construction. The only encoder entry point
// runs on the main actor, and the completion handler signals the semaphore.
private final class OrbRenderer: @unchecked Sendable {
    private let queue: MTLCommandQueue
    private let mesh: MTLBuffer
    private let count: Int
    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let slots = DispatchSemaphore(value: 2)

    private enum Failure: Error { case metalResources }

    init(_ device: MTLDevice) throws {
        let source = try device.makeLibrary(source: orbShader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = source.makeFunction(name: "orbVertex")
        descriptor.fragmentFunction = source.makeFunction(name: "orbFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let depthInfo = MTLDepthStencilDescriptor()
        depthInfo.depthCompareFunction = .less
        depthInfo.isDepthWriteEnabled = true

        // The sphere uses the full mesh. The trefoil sweeps a 32-sided tube
        // around its centerline using only the first 32 rows of the same mesh.
        var indices: [UInt16] = []
        indices.reserveCapacity(256 * 128 * 6)
        for row in 0..<128 {
            for col in 0..<256 {
                let a = UInt16(row * 257 + col)
                indices.append(contentsOf: [a, a + 1, a + 257, a + 257, a + 1, a + 258])
            }
        }
        guard let queue = device.makeCommandQueue(),
            let depth = device.makeDepthStencilState(descriptor: depthInfo),
            let mesh = device.makeBuffer(bytes: indices, length: indices.count * 2, options: .storageModeShared)
        else { throw Failure.metalResources }
        self.mesh = mesh
        count = indices.count
        self.queue = queue
        self.depth = depth
    }

    @MainActor
    func submit(_ input: OrbInput, to view: MTKView) {
        guard slots.wait(timeout: .now()) == .success else { return }
        guard let command = queue.makeCommandBuffer(),
            let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
            let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else {
            slots.signal()
            return
        }
        var data = input
        data.scene.z = 2 / Float(max(1, view.drawableSize.width))
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setVertexBytes(&data, length: MemoryLayout<OrbInput>.stride, index: 0)
        encoder.setFragmentBytes(&data, length: MemoryLayout<OrbInput>.stride, index: 0)
        if input.scene.x == Orb.ferro.index || input.scene.x == Orb.torus.index {
            let indexCount = input.scene.x == Orb.torus.index ? 32 * 256 * 6 : count
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: indexCount, indexType: .uint16,
                indexBuffer: mesh, indexBufferOffset: 0)
        } else {
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
        command.addCompletedHandler { [slots] _ in slots.signal() }
        command.present(drawable)
        command.commit()
    }
}
