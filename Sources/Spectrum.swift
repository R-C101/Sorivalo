import Accelerate
import Foundation

typealias Bands = SIMD32<Float>

// All scratch storage is allocated before starting the audio device.
final class Spectrum {
    private static let n = 2048
    private let setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private var real = [Float](repeating: 0, count: n / 2)
    private var imag = [Float](repeating: 0, count: n / 2)
    private var window = [Float](repeating: 0, count: n)
    private var map = [Int](repeating: -1, count: n / 2)
    private var filled = 0
    private(set) var levels = Bands.zero

    init(rate: Double) {
        vDSP_hann_window(&window, vDSP_Length(Self.n), Int32(vDSP_HANN_NORM))
        for i in 1..<map.count {
            let frequency = Double(i) * rate / Double(Self.n)
            if frequency <= 16000 {
                map[i] = min(31, Int(32 * log1p(frequency / 160) / log(101)))
            }
        }
    }
    deinit { vDSP_destroy_fftsetup(setup) }

    func feed(_ samples: UnsafeBufferPointer<Float>) {
        for value in samples {
            let sample = value * window[filled]
            if filled & 1 == 0 { real[filled / 2] = sample } else { imag[filled / 2] = sample }
            filled += 1
            if filled == Self.n {
                transform()
                filled = 0
            }
        }
    }
    private func transform() {
        real.withUnsafeMutableBufferPointer { re in
            imag.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zrip(setup, &split, 1, 11, FFTDirection(FFT_FORWARD))
            }
        }
        var peak = Bands.zero
        for i in 1..<map.count where map[i] >= 0 {
            let power = real[i] * real[i] + imag[i] * imag[i]
            peak[map[i]] = max(peak[map[i]], power)
        }
        for i in 0..<32 {
            let v = min(1, log1pf(sqrtf(peak[i]) * 0.5) / 5)
            levels[i] = max(v, levels[i] * 0.75)
        }
    }
}
