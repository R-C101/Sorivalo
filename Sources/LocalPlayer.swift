import AVFAudio
import Foundation
import os

/// Local transport and analyzer. Opening a file never starts the audio device.
/// Only the main actor changes the graph or advances its playback generation.
@MainActor
final class LocalPlayer {
    enum Failure: LocalizedError {
        case noFile, invalidFormat, noOutput, interrupted

        var errorDescription: String? {
            switch self {
            case .noFile: return "Choose an audio file to play."
            case .invalidFormat: return "This file has no playable audio."
            case .noOutput: return "Choose a working Mac sound output, then try Play again."
            case .interrupted: return "The audio output changed. Press Play to resume."
            }
        }
    }

    private var file: AVAudioFile?
    private var graph: Graph?
    private var generation: UInt = 0
    // Non-nil only while a paused segment is still scheduled on the node.
    private var pendingSuspend: Task<Void, Never>?
    private var startFrame: AVAudioFramePosition = 0
    private var cursor: AVAudioFramePosition = 0
    private let tuning = OSAllocatedUnfairLock(initialState: Reactivity())
    private(set) var playing = false
    private(set) var ended = false
    var onEnded: (() -> Void)?
    var onError: ((Error) -> Void)?

    #if TESTING
        var renderOffline = false
        var offlineEngine: AVAudioEngine? { graph?.engine }
    #endif

    var spectrumEnabled = false {
        didSet {
            guard oldValue != spectrumEnabled else { return }
            let enabled = spectrumEnabled
            graph?.worker?.needsSpectrum.withLock { $0 = enabled }
        }
    }

    func setSensitivity(_ value: Double) {
        tuning.withLock { $0 = Reactivity(value) }
    }

    var reading: OutputTap.Reading {
        graph?.worker?.reading.withLock { $0 } ?? .init()
    }

    /// The player timeline resets on stop and may temporarily disappear while
    /// reconfiguring an output. Hold the last good frame across that gap.
    var position: Double {
        guard let file else { return 0 }
        let rate = file.processingFormat.sampleRate
        if playing, let graph, let rendered = graph.node.lastRenderTime,
            let time = graph.node.playerTime(forNodeTime: rendered),
            time.isSampleTimeValid, time.sampleRate > 0
        {
            let elapsed = Double(time.sampleTime) / time.sampleRate - graph.latency
            let offset = AVAudioFramePosition(max(0, elapsed) * rate)
            cursor = min(file.length, max(cursor, startFrame + offset))
        }
        return Double(cursor) / rate
    }

    @discardableResult
    func load(_ url: URL) throws -> Double {
        guard url.isFileURL else { throw Failure.invalidFormat }
        let next = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = next.processingFormat
        guard format.channelCount > 0, format.sampleRate.isFinite, format.sampleRate > 0, next.length > 0
        else { throw Failure.invalidFormat }
        stop()
        file = next
        return Double(next.length) / format.sampleRate
    }

    func play() throws {
        guard !playing else { return }
        guard let file else { throw Failure.noFile }
        if pendingSuspend != nil {
            cancelSuspend()
            if let graph, graph.engine.isRunning {
                // Preserve startFrame and the original completion callback.
                graph.node.play()
                playing = true
                return
            }
            // The output changed before its configuration notification arrived.
            generation &+= 1
            graph = nil
        }
        if cursor >= file.length { cursor = 0 }
        ended = false
        do {
            let graph = try graph ?? makeGraph(for: file)
            self.graph = graph
            try graph.monitor(tuning: tuning, spectrum: spectrumEnabled)
            startFrame = cursor
            generation &+= 1
            let token = generation
            let callback: AVAudioPlayerNodeCompletionCallbackType =
                graph.engine.isInManualRenderingMode ? .dataRendered : .dataPlayedBack

            // A segment count is UInt32, while a file offset is Int64. Split
            // long recordings without rounding their offsets through seconds.
            var start = startFrame
            while file.length - start > AVAudioFramePosition(UInt32.max) {
                graph.node.scheduleSegment(file, startingFrame: start, frameCount: .max, at: nil)
                start += AVAudioFramePosition(UInt32.max)
            }
            graph.node.scheduleSegment(
                file, startingFrame: start, frameCount: AVAudioFrameCount(file.length - start),
                at: nil, completionCallbackType: callback
            ) { @Sendable [weak self] _ in
                // stop() may invoke the completion handler while unscheduling.
                // Never call back into the engine on that completion thread.
                Task { @MainActor in self?.finish(token) }
            }
            try graph.engine.start()
            graph.latency = graph.engine.isInManualRenderingMode ? 0 : graph.node.outputPresentationLatency
            graph.node.play()
            playing = true
        } catch {
            generation &+= 1
            graph = nil
            throw error
        }
    }

    func pause() {
        guard playing else { return }
        _ = position
        // Near EOF the final samples may already be in the device's buffer.
        // Invalidate that completion now and resume from the audible cursor.
        guard let file, let graph, graph.engine.isRunning,
            Double(file.length - cursor) / file.processingFormat.sampleRate > graph.latency + 0.25
        else {
            suspend()
            return
        }
        graph.node.pause()
        playing = false
        // A quick resume skips device startup, decoding setup and tap installation.
        // Release the analyzer and pause the engine if the user stays away.
        pendingSuspend = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.suspend()
        }
    }

    func seek(to seconds: Double) throws {
        guard let file else { throw Failure.noFile }
        guard seconds.isFinite else { return }
        let resume = playing
        if resume || pendingSuspend != nil { suspend() }
        let frames = max(0, seconds) * file.processingFormat.sampleRate
        cursor = frames >= Double(file.length) ? file.length : AVAudioFramePosition(frames.rounded())
        ended = cursor >= file.length
        if resume && !ended { try play() }
    }

    func stop() {
        cancelSuspend()
        generation &+= 1
        playing = false
        ended = false
        graph = nil
        file = nil
        cursor = 0
        startFrame = 0
    }

    private func cancelSuspend() {
        pendingSuspend?.cancel()
        pendingSuspend = nil
    }

    private func suspend() {
        cancelSuspend()
        generation &+= 1
        playing = false
        graph?.suspend()
    }

    private func finish(_ token: UInt) {
        guard generation == token else { return }
        // A completion queued before pause must never advance the queue or
        // leave a drained segment available to the fast resume path.
        if pendingSuspend != nil {
            suspend()
            return
        }
        guard playing, let file, graph?.engine.isRunning == true else { return }
        suspend()
        cursor = file.length
        ended = true
        onEnded?()
    }

    private func makeGraph(for file: AVAudioFile) throws -> Graph {
        let engine = AVAudioEngine()
        #if TESTING
            if renderOffline {
                // Must precede any access to outputNode or mainMixerNode.
                guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)
                else { throw Failure.invalidFormat }
                try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
                guard engine.isInManualRenderingMode else { throw Failure.noOutput }
            }
        #endif
        let output = engine.outputNode.outputFormat(forBus: 0)
        guard output.channelCount > 0, output.sampleRate > 0 else { throw Failure.noOutput }
        let graph = Graph(engine: engine, format: file.processingFormat)
        if !engine.isInManualRenderingMode {
            let identity = ObjectIdentifier(graph)
            graph.observer = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let graph = self.graph, identity == ObjectIdentifier(graph),
                        !graph.engine.isRunning
                    else { return }
                    let interrupted = self.playing
                    _ = self.position
                    self.suspend()
                    // A headphone disconnect must not redirect music to the
                    // speakers without a new Play action.
                    self.graph = nil
                    if interrupted { self.onError?(Failure.interrupted) }
                }
            }
        }
        return graph
    }

    private final class Graph {
        let engine: AVAudioEngine
        let node = AVAudioPlayerNode()
        var observer: NSObjectProtocol?
        var worker: OutputTap.Worker?
        var latency = 0.0

        init(engine: AVAudioEngine, format: AVAudioFormat) {
            self.engine = engine
            engine.attach(node)
            // Leave the mixer → hardware connection automatic so the mixer
            // performs any sample-rate or channel-count conversion.
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }

        func monitor(tuning: OSAllocatedUnfairLock<Reactivity>, spectrum: Bool) throws {
            let mixer = engine.mainMixerNode
            let format = mixer.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else { throw Failure.noOutput }
            guard format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
                let consumer = OutputTap.Worker(rate: format.sampleRate, tuning: tuning, local: true)
            else { return }  // Keep playback available even if visualization cannot start.
            consumer.needsSpectrum.withLock { $0 = spectrum }
            worker = consumer
            mixer.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable [consumer] buffer, _ in
                // A strong capture keeps the ring alive through the last callback.
                RimQueueWritePCM(consumer.fifo, buffer.audioBufferList, buffer.frameLength)
            }
        }

        func suspend() {
            node.stop()
            engine.pause()
            if worker != nil {
                engine.mainMixerNode.removeTap(onBus: 0)
                worker = nil
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            suspend()
            engine.stop()
        }
    }
}
