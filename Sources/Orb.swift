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
    case lathe = "Sound Lathe"
    case tesla = "Tesla Coil"

    var index: Float {
        switch self {
        case .off: return 0
        case .ferro: return 1
        case .retro: return 2
        case .plasma: return 3
        case .lava: return 4
        case .torus: return 5
        case .lathe: return 6
        case .tesla: return 7
        }
    }
}

/// One groove every eighth of a second, independent of display cadence.
/// Keep the strongest attack in each slice. The shader slides continuously
/// between slices so a peak travels down the glass without jumping.
struct LatheHistory {
    private var track: Track?
    private var slice = 0
    private(set) var grooves: Bands = .zero

    mutating func record(_ song: Track, at time: Double, strength: Float) -> Float {
        let phase = max(0, time) * 8
        let index = Int(phase)
        let steps = index - slice
        if track != song || steps < 0 || steps > 5 {
            grooves = Bands(repeating: strength)
            track = song
        } else if steps > 0 {
            for i in stride(from: 31, through: steps, by: -1) {
                grooves[i] = grooves[i - steps]
            }
            for i in 0..<steps { grooves[i] = strength }
        } else {
            grooves[0] = max(strength, grooves[0])
        }
        slice = index
        return Float(phase - Double(index))
    }
}

/// This layout is shared with the MSL uniform buffer. Keeping each lane at
/// 16-byte alignment avoids relying on the packing of Swift Bool or CGFloat.
struct OrbInput: Equatable {
    var scene: SIMD4<Float>
    var levels: SIMD4<Float>
    var warm: SIMD4<Float>
    var cool: SIMD4<Float>
    var viewport = SIMD4<Float>(0, 0, 1, 1)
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
        if frame.orb == .torus || frame.orb == .tesla {
            spectrum = frame.reduced ? Bands(repeating: 0.25) : frame.bands
        }
    }
}

final class OrbView: NSView, MTKViewDelegate {
    private var metal: MTKView?
    private var renderer: OrbRenderer?
    private var input: OrbInput?
    private var started = false
    private var resolution: RenderResolution = .high
    private var fallback: (Frame, Sleeve, SceneField)?
    private var lastUpdate = CACurrentMediaTime()
    private var history = LatheHistory()

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Retain the compiled pipeline, but drop the old software frame and
    /// Metal's size-dependent attachments until the visual is shown again.
    func suspend() {
        guard input != nil else { return }
        isHidden = true
        input = nil
        fallback = nil
        history = LatheHistory()
        metal?.releaseDrawables()
    }

    func update(_ frame: Frame, sleeve: Sleeve, field: SceneField) {
        guard frame.orb != .off else {
            suspend()
            return
        }
        if isHidden || resolution != frame.resolution {
            resolution = frame.resolution
            isHidden = false
            needsLayout = true
        }
        let now = CACurrentMediaTime()
        let dt = min(1, max(0, now - lastUpdate))
        lastUpdate = now
        var next = OrbInput(frame, sleeve: sleeve)
        next.viewport = field.viewport
        if frame.orb == .lathe {
            if frame.reduced {
                next.spectrum = Bands(repeating: 0.25)
            } else {
                let strength = 0.42 * next.levels.x + 0.38 * next.levels.y + 0.20 * next.levels.z
                next.scene.w = history.record(frame.track, at: frame.position, strength: strength)
                next.spectrum = history.grooves
            }
        }
        if let previous = input, !frame.reduced, previous.scene.x == next.scene.x {
            let amount = 1 - exp(-Float(dt) / 0.052)
            if frame.orb == .torus || frame.orb == .tesla {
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
            fallback = (frame, sleeve, field)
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
                Logger(subsystem: "Sorivalo", category: "Orb").error(
                    "Metal fallback: \(error.localizedDescription)")
            }
        }
    }

    override func layout() {
        super.layout()
        guard let metal, input != nil, !bounds.isEmpty else { return }
        metal.frame = bounds
        let scale = resolution.edgeScale(in: bounds, backing: window?.backingScaleFactor ?? 1)
        let shortSide = max(1, min(bounds.width, bounds.height))
        let density = min(scale, resolution.orbLimit / shortSide)
        let pixels = CGSize(width: ceil(bounds.width * density), height: ceil(bounds.height * density))
        if metal.drawableSize != pixels { metal.drawableSize = pixels }
        metal.needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(dirtyRect)
        if let (frame, sleeve, field) = fallback {
            Self.drawFallback(
                c, in: bounds, frame: frame, sleeve: sleeve, grooves: input?.spectrum,
                subject: field.subject.offsetBy(dx: -field.rect.minX, dy: -field.rect.minY))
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
final class OrbRenderer: @unchecked Sendable {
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
        encode(input, width: drawable.texture.width, into: encoder)
        encoder.endEncoding()
        command.addCompletedHandler { [slots] _ in slots.signal() }
        command.present(drawable)
        command.commit()
    }

    @MainActor
    func encode(_ input: OrbInput, width: Int, into encoder: MTLRenderCommandEncoder) {
        var data = input
        data.scene.z = 2 * input.viewport.z / Float(max(1, width))
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setVertexBytes(&data, length: MemoryLayout<OrbInput>.stride, index: 0)
        encoder.setFragmentBytes(&data, length: MemoryLayout<OrbInput>.stride, index: 0)
        let drops = input.scene.x == Orb.lava.index ? LavaFlow.drops(input) : LavaFlow.empty
        drops.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        if input.scene.x == Orb.ferro.index || input.scene.x == Orb.torus.index
            || input.scene.x == Orb.lathe.index
        {
            let indexCount = input.scene.x == Orb.torus.index ? 32 * 256 * 6 : count
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: indexCount, indexType: .uint16,
                indexBuffer: mesh, indexBufferOffset: 0)
        } else {
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }
}
