import CoreGraphics
import Foundation

/// Keep the subject aligned with the album or centered in solo mode. The
/// canvas around it is transparent, so light can travel past the album slot.
struct SceneField: Equatable {
    var rect: CGRect
    var subject: CGRect

    init(_ rect: CGRect, subject: CGRect? = nil) {
        self.rect = rect
        self.subject = subject ?? rect
    }

    var radius: CGFloat { max(1, min(subject.width, subject.height) / 2) }
    var viewport: SIMD4<Float> {
        let w = max(1, rect.width)
        let h = max(1, rect.height)
        return SIMD4(
            Float(2 * (subject.midX - rect.midX) / w), Float(2 * (subject.midY - rect.midY) / h),
            Float(w / (2 * radius)), Float(h / (2 * radius)))
    }
}

extension StageLayout {
    func field(for frame: Frame, controls: Bool) -> SceneField {
        let useAlbumSlot = frame.showArtwork && !overlay
        let slot = useAlbumSlot ? art : visualizerFrame(controls: controls)
        guard frame.orb == .tesla || frame.orb == .lava else { return SceneField(slot) }
        return SceneField(bounds, subject: useAlbumSlot ? art : bounds)
    }
}

/// Evaluate the emitters once per frame, outside the per-pixel shader. A
/// particle's generation is derived from playback time so pausing, seeking
/// and Reduce Motion all work without a simulation or a retained particle pool.
enum LavaFlow {
    static let count = 24
    static let empty = [SIMD4<Float>](repeating: .zero, count: count)

    static func drops(_ input: OrbInput) -> [SIMD4<Float>] {
        let t = input.scene.y
        let beat = input.levels.x
        let bass = input.levels.y
        let mid = input.levels.z
        let high = input.levels.w
        let spread = min(2.1, input.viewport.z)
        var drops = empty
        let cx = 0.095 * sin(t * 0.77)
        let cy = 0.09 * cos(t * 0.61) - 0.08
        drops[0] = SIMD4(cx, cy, 0.41 + 0.085 * bass, 0.5)
        for i in 1...3 {
            let phase = Float(i) * 2.0944 + t * 0.64
            let r = 0.30 + 0.08 * sin(phase * 3.7) + 0.10 * beat
            drops[i] = SIMD4(
                cx + cos(phase) * r, cy + sin(phase) * r,
                0.21 + 0.048 * cos(phase * 2.4), 0.5)
        }
        for i in 4..<count {
            let id = Float(i)
            let small = i >= 14
            let period: Float = (small ? 2.3 : 4.1) + random(id) * 3
            let clock = t / period + random(id + 58)
            let age = clock - floor(clock)
            let seed = id * 31 + floor(clock) * 101
            let angle = 6.283185 * (id * 0.381966 + 0.17 * random(seed))
            let sway = 0.14 * sin(4 * age + seed) + mid * 0.09 * cos(seed)
            let energy = small ? high : beat
            let distance = 0.14 + age * (1.04 + 0.42 * random(seed + 1)) + 0.19 * energy
            let x = cx + cos(angle + sway) * distance * (1 + age * (spread - 1))
            let y = cy + sin(angle + sway) * distance + 0.26 * age * age
            let base: Float = small ? 0.027 : 0.105
            let size = base * (0.68 + 1.04 * random(seed + 2)) * (1 + 0.38 * energy)
            let fade = min(1, min(age * 6, (1 - age) * 4))
            drops[i] = SIMD4(x, y, size * fade, random(seed + 3))
        }
        return drops
    }

    private static func random(_ seed: Float) -> Float {
        let value = sin(seed * 73.711 + 4.17) * 1329.2
        return value - floor(value)
    }
}
