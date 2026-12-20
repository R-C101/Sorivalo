#if TESTING
    import AVFAudio
    import AudioToolbox
    import Foundation
    import os

    extension LocalPlayer {
        private struct CheckFailure: LocalizedError {
            let message: String
            var errorDescription: String? { "Local player test failed: \(message)" }
        }

        /// Use a non-silent local fixture at least two seconds long. This never
        /// starts an engine unless it has already entered offline rendering mode.
        static func verifyOffline(_ url: URL) async throws {
            func check(_ ok: Bool, _ message: String) throws {
                guard ok else { throw CheckFailure(message: message) }
                print("OK  " + message)
            }

            let player = LocalPlayer()
            player.renderOffline = true
            defer { player.stop() }
            let duration = try player.load(url)
            try check(
                duration >= 2 && !player.playing && !player.ended && player.position == 0, "load stays paused")
            try player.seek(to: duration / 2)
            try check(abs(player.position - duration / 2) < 0.001 && !player.playing, "seek while paused")
            try player.seek(to: -1)
            try check(player.position == 0, "clamp negative seek")
            try player.seek(to: duration + 1)
            try check(
                player.ended && !player.playing && abs(player.position - duration) < 0.001, "seek past EOF")
            try player.seek(to: 0)
            player.setSensitivity(0.8)
            player.spectrumEnabled = true

            // Some sandboxes can decode audio but cannot resolve Apple's built-in
            // Audio Units. Asking for manual rendering there raises an ObjC exception.
            var component = AudioComponentDescription(
                componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_GenericOutput,
                componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
            guard AudioComponentFindNext(nil, &component) != nil else {
                let reading = try await verifyDecoder(url)
                try check(reading.signal > 0 && reading.levels.max() > 0, "decoded file feeds audio analyzer")
                print("SKIP  AVAudioEngine manual rendering needs Apple's GenericOutput Audio Unit")
                return
            }

            try player.play()
            guard let engine = player.offlineEngine, engine.isInManualRenderingMode,
                engine.manualRenderingMode == .offline,
                let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 1024)
            else { throw CheckFailure(message: "offline rendering not configured") }

            func render(_ buffers: Int) async throws -> Float {
                var peak: Float = 0
                var rendered = 0
                for _ in 0..<(buffers + 30) {
                    guard rendered < buffers, player.playing else { break }
                    let status = try engine.renderOffline(buffer.frameCapacity, to: buffer)
                    if status == .cannotDoInCurrentContext {
                        try await Task.sleep(for: .milliseconds(3))
                        continue
                    }
                    guard status == .success, let values = buffer.floatChannelData else {
                        throw CheckFailure(message: "offline render \(status.rawValue)")
                    }
                    for channel in 0..<Int(buffer.format.channelCount) {
                        for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(values[channel][i])) }
                    }
                    rendered += 1
                    // Keep the fixture's virtual clock near the DSP worker's clock.
                    try await Task.sleep(for: .milliseconds(20))
                }
                return peak
            }

            let peak = try await render(52)
            try check(peak > 0.0001 && player.playing, "offline playback renders non-silent PCM")
            try check(abs(player.position - 52.0 * 1024 / 48000) < 0.08, "playhead follows rendered samples")
            try check(
                player.reading.signal > 0 && player.reading.levels.max() > 0, "mixer tap feeds the spectrum")
            player.pause()
            let held = player.position
            try await Task.sleep(for: .milliseconds(40))
            try check(
                !player.playing && !player.ended && player.position == held && engine.isRunning,
                "short pause holds position and keeps the engine ready")
            try player.play()
            for _ in 0..<6 {
                player.pause()
                try player.play()
            }
            _ = try await render(8)
            try check(
                player.playing && abs(player.position - held - 8.0 * 1024 / 48000) < 0.08,
                "rapid pause and resume preserve the playback timeline")
            player.pause()
            try player.seek(to: duration / 4)
            try check(
                !player.playing && !engine.isRunning && abs(player.position - duration / 4) < 0.001,
                "seeking during a short pause discards the old segment")
            try player.play()
            _ = try await render(8)
            try check(
                abs(player.position - duration / 4 - 8.0 * 1024 / 48000) < 0.08,
                "resume follows the seek made during pause")
            player.pause()
            let resting = player.position
            try await Task.sleep(for: .milliseconds(1700))
            try check(
                !engine.isRunning && !player.playing && player.position == resting && player.reading.signal < 0,
                "idle pause suspends the engine and releases the analyzer")
            try player.play()
            _ = try await render(8)
            try check(player.position > resting + 0.08, "resume after an idle pause")
            try player.seek(to: duration / 3)
            _ = try await render(8)
            try check(
                abs(player.position - duration / 3 - 8.0 * 1024 / 48000) < 0.08, "live seek and reschedule")
            try player.seek(to: duration - 0.25)
            _ = try await render(3)
            player.pause()
            try await Task.sleep(for: .milliseconds(50))
            try check(
                !engine.isRunning && !player.ended && !player.playing,
                "pausing near EOF invalidates completion without advancing")
            try player.play()
            _ = try await render(36)
            try await Task.sleep(for: .milliseconds(50))
            try check(player.ended && !player.playing && abs(player.position - duration) < 0.001, "natural EOF")
            try player.play()
            _ = try await render(6)
            try check(!player.ended && player.position < 0.3, "replay after EOF")
            player.stop()
            try await Task.sleep(for: .milliseconds(40))
            try check(
                player.position == 0 && !player.ended && !player.playing, "stop cancels pending completion")
        }

        private static func verifyDecoder(_ url: URL) async throws -> OutputTap.Reading {
            let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
            let format = file.processingFormat
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096),
                let worker = OutputTap.Worker(
                    rate: format.sampleRate,
                    tuning: OSAllocatedUnfairLock(initialState: Reactivity()), local: true)
            else { throw CheckFailure(message: "decoder buffers") }
            worker.needsSpectrum.withLock { $0 = true }
            for _ in 0..<24 {
                try file.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                RimQueueWritePCM(worker.fifo, buffer.audioBufferList, buffer.frameLength)
                try await Task.sleep(for: .milliseconds(24))
                let result = worker.reading.withLock { $0 }
                if result.signal > 0 && result.levels.max() > 0 { return result }
            }
            return worker.reading.withLock { $0 }
        }
    }
#endif
