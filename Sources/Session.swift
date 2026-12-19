import Cocoa

/// The UI samples a local clock. Network and Music results only commit if their
/// corresponding track and request are still current.
@MainActor
final class ListeningSession {
    let preferences: Preferences
    private let music = Music()
    private let tap = OutputTap()
    private var audioGeneration = 0
    private var polling: Task<Void, Never>?
    private var lookup: Task<Void, Never>?
    private var cover: Task<Void, Never>?
    private var current: Track?
    private var state = Frame()
    private var clock = PlaybackClock()
    private var original = demo
    private var community = false
    private var live: Bool?
    private var motionReduced = false
    private var quality = ""
    private var algorithm = WordAlgorithm.adaptive
    private var failures = 0
    private var now: Double { CACurrentMediaTime() }
    var onSleeve: ((Sleeve?) -> Void)?
    var onError: ((String, String) -> Void)?

    init(_ preferences: Preferences) {
        self.preferences = preferences
        updateMotion()
    }

    func updateMotion() { motionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    func stop() {
        polling?.cancel()
        lookup?.cancel()
        cover?.cancel()
        stopAudio()
    }

    func apply() {
        let p = preferences
        let estimate = p.estimate || !p.follow
        let newProvider = p.community != community
        community = p.community
        let newSource = live != p.follow
        if newSource {
            stop()
            current = nil
            live = p.follow
            state = Frame()
            p.offset = 0
            onSleeve?(nil)
            clock.set(0, at: now, running: !p.follow, reset: true)
            p.playing = !p.follow
            if p.follow {
                waiting("Connecting to Music…")
                startPolling()
            } else {
                original = demo
            }
        } else if newProvider, let current {
            fetch(current)
        }
        state.configurePresentation(
            orb: p.orb, lyrics: p.lyrics, artwork: p.artwork, visualizerOnly: p.visualizerOnly)
        state.background = p.background
        state.light = p.light
        state.brightness = p.brightness
        if state.resolution != p.resolution, let current { loadCover(current) }
        state.resolution = p.resolution
        state.lightweight = p.lightweight
        configureAnalyzer()
        if state.estimateWords != estimate || newSource || algorithm != p.algorithm {
            algorithm = p.algorithm
            state.estimateWords = estimate
            display(original)
        }
    }

    private func display(_ raw: Score) {
        original = raw
        state.score = state.estimateWords ? raw.estimated(using: algorithm) : raw.lineSynced()
        quality = state.score.quality
        preferences.transcript = raw.plain
        let origin = raw.source.isEmpty ? "" : raw.source + " · "
        preferences.timing = preferences.follow ? origin + quality : "Preview · simulated timing"
    }

    private func waiting(_ message: String) {
        lookup?.cancel()
        cover?.cancel()
        if current != nil { onSleeve?(nil) }
        current = nil
        clock.set(0, at: now, running: false, reset: true)
        preferences.playing = false
        state.track = Track(name: "Rimlight", artist: "Apple Music", album: "", duration: 0)
        state.source = "Apple Music"
        state.message = message
        if !original.cues.isEmpty || !original.plain.isEmpty { display(Score()) }
    }

    func reload() {
        guard preferences.follow else { return }
        if let current {
            fetch(current)
            loadCover(current)
        }
        startPolling()
    }

    private func startPolling() {
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                var interval = 0.45
                do {
                    let snapshot = try await self.music.read()
                    guard !Task.isCancelled else { return }
                    self.receive(snapshot)
                    self.failures = 0
                } catch {
                    guard !Task.isCancelled else { return }
                    self.failures += 1
                    interval = 1.25
                    if self.current == nil || self.failures >= 3 {
                        switch error {
                        case Music.Failure.permission:
                            self.waiting("Allow Music in Automation settings")
                            interval = 4
                        case Music.Failure.idle: self.waiting("Play a song in Music")
                        case Music.Failure.unavailable(let code, let reason):
                            self.waiting(String(reason.prefix(72)))
                            self.state.source = "Music error \(code)"
                        default: self.waiting("Couldn’t read Music · ⌘R to retry")
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func receive(_ snapshot: Music.Snapshot) {
        let track = snapshot.track
        let changed = track != current
        clock.set(snapshot.position, at: snapshot.sampledAt, running: snapshot.playing, reset: changed)
        if preferences.playing != snapshot.playing { preferences.playing = snapshot.playing }
        state.source = snapshot.playing ? "Apple Music" : "Apple Music paused"
        guard changed else { return }
        current = track
        state.track = track
        preferences.offset = 0
        display(Score())
        onSleeve?(nil)
        fetch(track)
        loadCover(track)
    }

    private func fetch(_ track: Track) {
        lookup?.cancel()
        state.message = state.score.cues.isEmpty ? "Looking up lyrics…" : ""
        lookup = Task { [weak self, community] in
            do {
                let score = try await Lyrics.fetch(track, useAMLL: community)
                guard let self, !Task.isCancelled, self.current == track else { return }
                self.display(score)
                self.state.message =
                    score.cues.isEmpty
                    ? (score.plain.isEmpty ? "No synced lyrics" : "Untimed lyrics · Open transcript") : ""
            } catch {
                guard let self, !Task.isCancelled, self.current == track else { return }
                if self.state.score.cues.isEmpty { self.state.message = "Lyrics offline · ⌘R to retry" }
            }
        }
    }

    private func loadCover(_ track: Track) {
        cover?.cancel()
        let limit = preferences.resolution.coverLimit
        cover = Task { [weak self, music] in
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
                guard !Task.isCancelled else { return }
                if let image = await music.artwork(maxPixels: limit) {
                    let sleeve = await Task.detached(priority: .userInitiated) { Sleeve(image) }.value
                    guard let self, !Task.isCancelled, self.current == track else { return }
                    self.onSleeve?(sleeve)
                    return
                }
            }
        }
    }

    func importLyrics(_ url: URL) {
        guard let track = current else {
            onError?("Choose a song first", "Play the matching track in Music before importing a lyric file.")
            return
        }
        lookup?.cancel()
        lookup = Task { [weak self] in
            let score = await Task.detached { () -> Score? in
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
                    let data = try? Data(contentsOf: url)
                else { return nil }
                if url.pathExtension.lowercased() == "ttml" { return Score.ttml(data) }
                guard let text = String(data: data, encoding: .utf8) else { return nil }
                return Score.lrc(text, duration: track.duration)
            }.value
            guard let self, !Task.isCancelled, self.current == track else { return }
            guard var score, !score.cues.isEmpty else {
                self.onError?("No timed lyrics found", "Use a UTF-8 LRC or TTML file smaller than 2 MB.")
                if self.state.score.cues.isEmpty { self.fetch(track) }
                return
            }
            score.source = "Local file"
            self.display(score)
            self.state.message = ""
        }
    }

    func transport(_ direction: Int) {
        if !preferences.follow {
            let position = clock.value(now).truncatingRemainder(dividingBy: 20)
            let target = (position + Double(direction) * 3 + 20).truncatingRemainder(dividingBy: 20)
            clock.set(target, at: now, running: direction == 0 ? !clock.playing : clock.playing, reset: true)
            preferences.playing = clock.playing
            return
        }
        Task {
            do {
                try await music.perform(direction == 0 ? .playPause : direction < 0 ? .previous : .next)
                if preferences.follow { startPolling() }
            } catch {
                onError?(
                    "Playback unavailable",
                    "Open Music and allow Rimlight in System Settings → Privacy & Security → Automation.")
            }
        }
    }

    private func configureAnalyzer() {
        tap.setSensitivity(preferences.sensitivity)
        // Only modes that draw individual bands need a Fourier transform.
        switch preferences.light {
        case .bars, .strips, .wave, .meter, .stars, .glass: tap.spectrumEnabled = true
        default: tap.spectrumEnabled = state.orb != .off || state.lyrics == .chimes
        }
    }

    private func stopAudio() {
        audioGeneration += 1
        tap.stop()
        preferences.audio = false
        preferences.connecting = false
    }

    func toggleAudio() {
        guard preferences.follow, !preferences.connecting else { return }
        if preferences.audio {
            stopAudio()
            return
        }
        preferences.connecting = true
        let request = audioGeneration
        tap.start { [weak self] error in
            guard let self, self.audioGeneration == request else { return }
            self.preferences.connecting = false
            if let error {
                self.onError?(
                    "Couldn’t start system audio",
                    "Check Privacy & Security → Screen & System Audio Recording and your selected sound output. (\(error))"
                )
                return
            }
            self.preferences.audio = true
            self.configureAnalyzer()
        }
    }

    func frame(at t: Double) -> Frame {
        let p = preferences
        state.position = p.follow ? clock.value(t) : clock.value(t).truncatingRemainder(dividingBy: 20)
        state.offset = p.offset - (p.follow ? p.delay : 0)
        let sample = p.audio ? tap.reading : OutputTap.Reading()
        if sample.drops > 12 && p.audio {
            stopAudio()
            onError?(
                "Switched to lyric lighting",
                "Audio analysis fell behind. Rimlight stopped capturing system audio to reduce load.")
        }
        let signal = p.audio && t - sample.signal < 0.5
        let tuning = Reactivity(p.sensitivity)
        let response: Double
        if !clock.playing {
            response = 0
        } else if signal {
            response = sample.rhythm.response(at: t, decay: p.decay.rate)
        } else {
            let elapsed =
                p.follow
                ? state.position + state.offset - (state.cue?.start ?? -100)
                : state.position.truncatingRemainder(dividingBy: 0.5)
            response = exp(-max(0, elapsed) * p.decay.rate)
        }
        state.pulse = tuning.pulse(response)
        if tap.spectrumEnabled && clock.playing {
            state.updateBands(signal ? sample.levels : nil, tuning: tuning)
        } else {
            state.bands = .zero
        }
        state.reduced = motionReduced || p.reduceMotion
        let mode =
            !p.follow
            ? "Simulated beats" : signal ? "System beats" : p.audio ? "No audio signal" : "Lyric pulse"
        let shift = abs(state.offset) > 0.005 ? String(format: "   %+.2f s", state.offset) : ""
        state.status = (state.score.cues.isEmpty ? "" : quality + shift + "   ·   ") + mode
        return state
    }
}
