import CoreAudio
import Foundation
import QuartzCore
import os

protocol SystemAudioInput: AnyObject {
    var spectrumEnabled: Bool { get set }
    var reading: OutputTap.Reading { get }
    func setSensitivity(_ value: Double)
    func start(completion: @escaping @MainActor (Error?) -> Void)
    func stop()
}

final class OutputTap: SystemAudioInput, @unchecked Sendable {
    struct Reading {
        var rhythm = Rhythm()
        var signal = -100.0
        var levels = Bands.zero
        var drops: UInt32 = 0
    }
    private var tap = AudioObjectID(0), device = AudioObjectID(0)
    private var io: AudioDeviceIOProcID?
    // Only deviceQueue touches HAL identifiers. Readers obtain a short-lived
    // strong reference, so an old analyzer can drain safely during shutdown.
    private let deviceQueue = DispatchQueue(label: "Rimlight.Device", qos: .userInitiated)
    private let worker = OSAllocatedUnfairLock<Worker?>(initialState: nil)
    private let tuning = OSAllocatedUnfairLock(initialState: Reactivity())
    func setSensitivity(_ value: Double) {
        tuning.withLock { $0 = Reactivity(value) }
    }
    var spectrumEnabled = false {
        didSet {
            guard oldValue != spectrumEnabled else { return }
            worker.withLock { $0 }?.needsSpectrum.withLock { $0 = spectrumEnabled }
        }
    }
    var reading: Reading { worker.withLock { $0 }?.reading.withLock { $0 } ?? Reading() }

    func start(completion: @escaping @MainActor (Error?) -> Void) {
        let spectrum = spectrumEnabled
        deviceQueue.async { [self] in
            do {
                try connect(spectrum: spectrum)
                DispatchQueue.main.async { completion(nil) }
            } catch { DispatchQueue.main.async { completion(error) } }
        }
    }

    func stop() { deviceQueue.async { [self] in disconnect() } }

    struct Failure: Error {
        let code: OSStatus
        var isPermissionError: Bool {
            code == kAudioDevicePermissionsError || code == OSStatus(EPERM) || code == OSStatus(EACCES)
        }
    }
    private func check(_ code: OSStatus) throws {
        if code != noErr { throw Failure(code: code) }
    }

    private func connect(spectrum: Bool) throws {
        disconnect()
        let desc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        desc.name = "Rimlight beat detection"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        do {
            try check(AudioHardwareCreateProcessTap(desc, &tap))
            var format = AudioStreamBasicDescription()
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioTapPropertyFormat,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout.size(ofValue: format))
            try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format))
            guard format.mFormatID == kAudioFormatLinearPCM,
                format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                format.mBitsPerChannel == 32, format.mChannelsPerFrame == 1,
                (8000...384000).contains(format.mSampleRate)
            else { throw Failure(code: -1) }
            let config: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Rimlight Input",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: false,
                kAudioAggregateDeviceTapListKey: [
                    [
                        kAudioSubTapUIDKey: desc.uuid.uuidString,
                        kAudioSubTapDriftCompensationKey: true,
                    ]
                ],
            ]
            try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device))
            var rate = format.mSampleRate
            address.mSelector = kAudioDevicePropertyNominalSampleRate
            size = UInt32(MemoryLayout<Double>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) != noErr
                || !(8000...384000).contains(rate)
            {
                rate = format.mSampleRate
            }
            guard let newWorker = Worker(rate: rate, tuning: tuning) else { throw Failure(code: -2) }
            worker.withLock { $0 = newWorker }
            newWorker.needsSpectrum.withLock { $0 = spectrum }
            try check(
                AudioDeviceCreateIOProcID(device, RimCapture, UnsafeMutableRawPointer(newWorker.fifo), &io))
            try check(AudioDeviceStart(device, io))
        } catch {
            disconnect()
            throw error
        }
    }
    // This queue has no scheduling dependency on Core Audio. Stale data is
    // discarded after a backlog instead of catching up at the cost of playback.
    final class Worker: @unchecked Sendable {
        let fifo: OpaquePointer
        let needsSpectrum = OSAllocatedUnfairLock(initialState: false)
        let reading = OSAllocatedUnfairLock(initialState: Reading())
        private var detector: RhythmDetector
        private let tuning: OSAllocatedUnfairLock<Reactivity>
        private let spectrum: Spectrum
        private let timer: DispatchSourceTimer
        private let scratch: UnsafeMutablePointer<Float>
        private let limit: Int

        init?(rate: Double, tuning: OSAllocatedUnfairLock<Reactivity>, local: Bool = false) {
            self.tuning = tuning
            guard let fifo = RimQueueCreate() else { return nil }
            self.fifo = fifo
            scratch = .allocate(capacity: 16384)
            timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "Rimlight.DSP", qos: .utility))
            detector = RhythmDetector(rate: rate)
            spectrum = Spectrum(rate: rate)
            limit = local ? 16384 : min(16384, max(2048, Int(rate * 0.06)))
            timer.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
            timer.setEventHandler { [weak self] in self?.drain() }
            timer.resume()
        }

        private func drain() {
            let count = Int(RimQueueRead(fifo, scratch, 16384))
            guard count > 0 else { return }
            let skip = max(0, count - limit)
            let samples = UnsafeBufferPointer(start: scratch.advanced(by: skip), count: count - skip)
            detector.feed(samples, endingAt: CACurrentMediaTime(), tuning: tuning.withLock { $0 })
            let analyze = needsSpectrum.withLock { $0 }
            if analyze { spectrum.feed(samples) }
            let bands = analyze ? spectrum.levels : Bands.zero
            reading.withLock { value in
                value.signal = detector.lastSignal
                value.rhythm = detector.rhythm
                value.levels = bands
                value.drops = RimQueueDrops(fifo)
            }
        }

        deinit {
            timer.cancel()
            RimQueueDispose(fifo)
            scratch.deallocate()
        }
    }

    private func disconnect() {
        if let io {
            AudioDeviceStop(device, io)
            AudioDeviceDestroyIOProcID(device, io)
        }
        io = nil
        if device != 0 {
            AudioHardwareDestroyAggregateDevice(device)
            device = 0
        }
        if tap != 0 {
            AudioHardwareDestroyProcessTap(tap)
            tap = 0
        }
        worker.withLock { $0 = nil }
    }
    deinit { disconnect() }
}

/// The HAL reports a cumulative counter. Only a burst of drops should stop
/// capture, never isolated scheduling blips over a long listening session.
struct DropWindow {
    private var previous: UInt32 = 0
    private var recent = [Double]()
    mutating func overloaded(_ count: UInt32, at time: Double) -> Bool {
        guard count != previous else { return false }
        defer { previous = count }
        if count < previous { recent.removeAll(keepingCapacity: true) }
        let added = Int(count < previous ? count : count - previous)
        while let first = recent.first, time - first > 2 { recent.removeFirst() }
        guard recent.count + added <= 12 else { return true }
        recent.append(contentsOf: repeatElement(time, count: added))
        return false
    }
}
