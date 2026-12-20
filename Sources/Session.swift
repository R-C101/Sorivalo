import Cocoa

/// The UI samples a local clock. Network and Music results only commit if their
/// corresponding track and request are still current.
@MainActor
final class ListeningSession {
    let preferences: Preferences
    private let music: any ExternalPlayer
    private let findLyrics: @Sendable (Track, Bool) async throws -> Score
    private let tap: any SystemAudioInput
    private var audioGeneration = 0
    private var lastSignalTime = 0.0
    private var dropWindow = DropWindow()
    private var transportTask: Task<Void, Never>?
    private var transportRevision = 0
    private var sourceRevision = 0
    private var polling: Task<Void, Never>?
    private var lookup: Task<Void, Never>?
    private var cover: Task<Void, Never>?
    private var current: Track?
    private var state = Frame()
    private var clock = PlaybackClock()
    private var original = demo
    private var community = false
    private var source: PlaybackSource?
    private var onlineLocal = false
    private let player = LocalPlayer()
    private var localMetadata: Task<Void, Never>?
    private var localOverride = false
    private var selectedURL: URL?
    private var localHasCover = false
    private var queue: LocalQueue { preferences.queue }
    private var motionReduced = false
    private var quality = ""
    private var algorithm = WordAlgorithm.adaptive
    private var failures = 0
    private var tourStart: Double?
    private var tour: StyleTour?
    private var now: Double { CACurrentMediaTime() }
    var onSleeve: ((Sleeve?) -> Void)?
    var onError: ((String, String) -> Void)?

    init(
        _ preferences: Preferences, tap: any SystemAudioInput = OutputTap(),
        music: any ExternalPlayer = Music(),
        findLyrics: @escaping @Sendable (Track, Bool) async throws -> Score = {
            try await Lyrics.fetch($0, useAMLL: $1)
        }
    ) {
        self.music = music
        self.findLyrics = findLyrics
        self.tap = tap
        self.preferences = preferences
        player.onEnded = { [weak self] in
            guard let self, self.preferences.source == .local else { return }
            if let next = self.queue.adjacent(1, wrap: false) {
                self.selectFile(next)
            } else {
                self.updateFilePlayback()
            }
        }
        player.onError = { [weak self] error in self?.fileError(error) }
        updateMotion()
    }

    func updateMotion() { motionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var touring: Bool { tourStart != nil }

    func toggleTour(at time: Double = CACurrentMediaTime()) {
        if touring {
            endTour()
        } else {
            tourStart = time
            tour = StyleTour.sequence.first
        }
        updatePresentation()
    }

    private func endTour() {
        tourStart = nil
        tour = nil
        if preferences.tourCaption != nil { preferences.tourCaption = nil }
    }

    func stop() {
        endTour()
        transportRevision &+= 1
        sourceRevision &+= 1
        transportTask?.cancel()
        transportTask = nil
        polling?.cancel()
        lookup?.cancel()
        cover?.cancel()
        localMetadata?.cancel()
        player.stop()
        stopAudio()
    }

    func apply() {
        // A manual style or source change always takes over immediately.
        if touring { endTour() }
        let p = preferences
        let estimate = p.estimate || p.source == .preview
        let newProvider = p.community != community
        let changedLocalLookup = onlineLocal != p.onlineLocal
        onlineLocal = p.onlineLocal
        community = p.community
        let newSource = source != p.source
        if newSource {
            stop()
            current = nil
            selectedURL = nil
            p.notice = nil
            p.songStyles = SongStyles()
            source = p.source
            state = Frame()
            p.offset = 0
            onSleeve?(nil)
            clock.set(0, at: now, running: p.source == .preview, reset: true)
            p.playing = p.source == .preview
            switch p.source {
            case .apple, .spotify:
                failures = 0
                waiting(.connecting(p.source))
                startPolling()
            case .local:
                original = Score()
                if queue.current != nil { selectFile(queue.index, play: false) } else { localIdle() }
            case .preview: original = demo
            }
        } else if let current {
            if p.source.isExternal {
                if newProvider { fetch(current) }
                if state.resolution != p.resolution { loadCover(current) }
            } else if p.source == .local
                && (changedLocalLookup || newProvider || state.resolution != p.resolution)
            {
                loadFileMetadata()
            }
        }
        updatePresentation()
        if newSource && p.source.isExternal && p.rememberSystemBeats {
            setSystemBeats(true)
        }
        state.brightness = p.brightness
        state.resolution = p.resolution
        state.lightweight = p.lightweight
        if state.estimateWords != estimate || newSource || algorithm != p.algorithm {
            algorithm = p.algorithm
            state.estimateWords = estimate
            display(original)
        }
    }

    private func updatePresentation() {
        let p = preferences
        // Resolve from the entire score, never from the instantaneous cue.
        // Instrumental breaks in a timed song must keep the last word.
        let automatic = p.autoVisuals && p.source != .preview && state.score.cues.isEmpty
        let orb = p.visibleOrb == .off ? .off : (tour?.orb ?? p.visibleOrb)
        let lights = p.visibleLight == .off ? .off : (tour?.light ?? p.visibleLight)
        let tourLyrics = orb == .off && tour?.lyrics == .off ? nil : tour?.lyrics
        let lyrics = p.visibleLyrics == .off ? .off : (tourLyrics ?? p.visibleLyrics)
        let solo = orb != .off && (automatic || tour?.lyrics == .off)
        state.configurePresentation(
            orb: orb, lyrics: automatic ? .off : lyrics,
            artwork: p.artwork, visualizerOnly: p.visualizerOnly || solo)
        state.showWordLine = p.showWordLine
        state.wordMotion = p.wordMotion
        state.background = p.source == .local && !localHasCover ? .black : p.background
        if state.light != lights { state.coastline = Coastline() }
        state.light = lights
        if touring {
            let caption = [
                state.orb == .off ? nil : state.orb.rawValue,
                state.lyrics == .off ? nil : state.lyrics.rawValue,
                state.light == .off ? nil : state.light.rawValue,
            ].compactMap { $0 }.joined(separator: "  ·  ")
            p.tourCaption = caption.isEmpty ? "Style tour" : caption
        }
        configureAnalyzer()
    }

    private func display(_ raw: Score) {
        original = raw
        state.score = state.estimateWords ? raw.estimated(using: algorithm) : raw.lineSynced()
        if !raw.cues.isEmpty { preferences.notice = nil }
        updatePresentation()
        quality = state.score.quality
        preferences.transcript = raw.plain
        let origin = raw.source.isEmpty ? "" : raw.source + " · "
        preferences.timing = preferences.source == .preview ? "Preview · simulated timing" : origin + quality
    }

    private func waiting(_ notice: PlaybackNotice) {
        guard current != nil || preferences.notice != notice else { return }
        lookup?.cancel()
        cover?.cancel()
        if current != nil { onSleeve?(nil) }
        current = nil
        clock.set(0, at: now, running: false, reset: true)
        preferences.playing = false
        state.track = Track(name: "Sorivalo", artist: preferences.source.rawValue, album: "", duration: 0)
        state.source = preferences.source.rawValue
        display(Score())
        preferences.notice = notice
    }

    func checkMusicAccess(for player: PlaybackSource) async throws {
        let workspace = NSWorkspace.shared
        guard let identifier = player.bundleID else { return }
        if NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty {
            guard let url = workspace.urlForApplication(withBundleIdentifier: identifier) else {
                throw Music.Failure.notInstalled
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            _ = try await workspace.openApplication(at: url, configuration: config)
        }
        try await music.checkAutomation(for: player)
    }

    func reload() {
        if preferences.source == .local {
            localOverride = false
            loadFileMetadata()
            return
        }
        guard preferences.source.isExternal else { return }
        if let current {
            fetch(current)
            loadCover(current)
        }
        startPolling()
    }

    func recheckPlayerAccess() {
        guard preferences.transportBlocked, source == preferences.source else { return }
        startPolling()
    }

    // Called after either a silent OS check or an explicit Retry. An old
    // result may clear its own denial, but never start another player's tap.
    func confirmedPlayerAccess(_ player: PlaybackSource) {
        guard player.isExternal else { return }
        preferences.setBlocked(false, for: player)
        guard source == player, preferences.source == player else { return }
        if preferences.rememberSystemBeats { setSystemBeats(true) }
    }

    private func startPolling() {
        guard transportTask == nil else { return }
        polling?.cancel()
        let player = preferences.source
        let previouslyDenied = preferences.transportBlocked
        if previouslyDenied { waiting(.permission(player)) }
        polling = Task { [weak self] in
            if previouslyDenied {
                guard let self, await self.music.automationAllowed(for: player),
                    !Task.isCancelled, self.preferences.source == player
                else { return }
                self.confirmedPlayerAccess(player)
            }
            while !Task.isCancelled {
                guard let self else { return }
                var interval = 0.45
                do {
                    let snapshot = try await self.music.read(for: player)
                    guard !Task.isCancelled else { return }
                    self.preferences.setBlocked(false, for: player)
                    self.receive(snapshot)
                    self.failures = 0
                } catch {
                    guard !Task.isCancelled else { return }
                    self.failures += 1
                    interval = 1.25
                    if case Music.Failure.permission = error {
                        self.preferences.setBlocked(true, for: player)
                        self.stopAudio()
                        self.waiting(.permission(player))
                        return
                    }
                    let notice = PlaybackNotice.playerIssue(error, source: player)
                    if case .install = notice { interval = 5 }
                    // Bridge one transient failed read while the player switches tracks.
                    if self.current == nil || self.failures >= 2 || notice != .play(player) {
                        self.waiting(notice)
                    }
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func receive(_ snapshot: Music.Snapshot) {
        let track = snapshot.track
        let changed = track != current
        clock.syncMusic(snapshot.position, at: snapshot.sampledAt, running: snapshot.playing, reset: changed)
        if preferences.playing != snapshot.playing { preferences.playing = snapshot.playing }
        guard changed else { return }
        current = track
        preferences.songStyles = SongStyles.next(preferences)
        state.track = track
        state.coastline = Coastline()
        preferences.offset = 0
        display(Score())
        onSleeve?(nil)
        fetch(track)
        loadCover(track)
    }

    private func fetch(_ track: Track) {
        guard preferences.source.isExternal || (preferences.source == .local && onlineLocal) else { return }
        lookup?.cancel()
        if state.score.cues.isEmpty { preferences.notice = .looking }
        lookup = Task { [weak self, community, findLyrics] in
            do {
                let score = try await findLyrics(track, community)
                guard let self, !Task.isCancelled, self.current == track else { return }
                // A failed or partial refresh must not discard better local or
                // imported timing, or an existing plain transcript.
                if score.cues.isEmpty
                    && (!self.original.cues.isEmpty
                        || (score.plain.isEmpty && !self.original.plain.isEmpty))
                {
                    self.finishLookup(self.original)
                } else {
                    self.finishLookup(score)
                }
            } catch {
                guard let self, !Task.isCancelled, self.current == track else { return }
                if self.state.score.cues.isEmpty {
                    self.preferences.notice = self.original.plain.isEmpty ? .offline : .plain
                }
            }
        }
    }

    private func finishLookup(_ score: Score) {
        display(score)
        if score.cues.isEmpty { preferences.notice = score.plain.isEmpty ? .missing : .plain }
    }

    private func loadCover(_ track: Track) {
        cover?.cancel()
        let limit = preferences.resolution.coverLimit
        let player = preferences.source
        cover = Task { [weak self, music] in
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
                guard !Task.isCancelled else { return }
                if let data = await music.artworkData(for: player), !Task.isCancelled,
                    let sleeve = await ArtworkDecoder.shared.sleeve(data, limit: limit)
                {
                    guard let self, !Task.isCancelled, self.current == track else { return }
                    self.onSleeve?(sleeve)
                    return
                }
            }
        }
    }

    func importLyrics(_ url: URL) {
        guard let track = current else {
            onError?(
                "Choose a song first",
                "Open a local file or play the matching song in Apple Music or Spotify first.")
            return
        }
        lookup?.cancel()
        if preferences.source == .local { localOverride = true }
        lookup = Task { [weak self] in
            let score = await LocalMetadata.importLyrics(at: url, duration: track.duration)
            guard let self, !Task.isCancelled else { return }
            guard var score, !score.cues.isEmpty else {
                self.onError?("No timed lyrics found", "Use a UTF-8 LRC or TTML file smaller than 2 MB.")
                if self.preferences.source == .local {
                    self.reload()
                } else if self.state.score.cues.isEmpty {
                    self.fetch(track)
                }
                return
            }
            score.source = "Local file"
            self.display(score)
        }
    }

    func transport(_ direction: Int) {
        guard !preferences.transportBlocked else { return }
        if preferences.source == .local {
            fileTransport(direction)
            return
        }
        if preferences.source == .preview {
            let position = clock.value(now).truncatingRemainder(dividingBy: 20)
            let target = (position + Double(direction) * 3 + 20).truncatingRemainder(dividingBy: 20)
            clock.set(target, at: now, running: direction == 0 ? !clock.playing : clock.playing, reset: true)
            preferences.playing = clock.playing
            return
        }
        // Show the requested state on this event, even when Music is still
        // answering an earlier poll. Preserve the order of rapid button taps.
        polling?.cancel()
        if direction == 0, current != nil {
            clock.toggle(at: now)
            preferences.playing = clock.playing
        }
        transportRevision &+= 1
        let revision = transportRevision
        let previous = transportTask
        let generation = sourceRevision
        let player = preferences.source
        let action: Music.Action = direction == 0 ? .playPause : direction < 0 ? .previous : .next
        transportTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, self.sourceRevision == generation,
                self.preferences.source == player
            else { return }
            do {
                try await self.music.perform(action, for: player)
            } catch {
                guard self.transportRevision == revision else { return }
                if direction == 0, self.current != nil {
                    self.clock.toggle(at: self.now)
                    self.preferences.playing = self.clock.playing
                }
                if case Music.Failure.permission = error {
                    self.preferences.setBlocked(true, for: player)
                    self.stopAudio()
                }
                self.waiting(.playerIssue(error, source: player))
            }
            guard self.transportRevision == revision else { return }
            self.transportTask = nil
            self.startPolling()
        }
    }

    private func configureAnalyzer() {
        tap.setSensitivity(preferences.sensitivity)
        player.setSensitivity(preferences.sensitivity)
        // Only modes that draw individual bands need a Fourier transform.
        switch state.light {
        case .bars, .strips, .wave, .meter, .stars, .glass, .coastline: tap.spectrumEnabled = true
        default: tap.spectrumEnabled = state.orb != .off || state.lyrics == .chimes
        }
        player.spectrumEnabled = tap.spectrumEnabled
    }

    private func stopAudio() {
        audioGeneration += 1
        tap.stop()
        preferences.audio = false
        preferences.missingSignal = false
        preferences.connecting = false
    }

    func toggleAudio() {
        setSystemBeats(!preferences.audio && !preferences.connecting)
    }

    func setSystemBeats(_ enabled: Bool, retry: Bool = false) {
        if !enabled {
            preferences.rememberSystemBeats = false
            stopAudio()
            return
        }
        if retry { preferences.audioBlocked = false }
        guard preferences.canStartBeats, !preferences.audio else { return }
        preferences.connecting = true
        let request = audioGeneration
        tap.start { [weak self] error in
            guard let self, self.audioGeneration == request else { return }
            self.preferences.connecting = false
            if let error {
                self.preferences.rememberSystemBeats = false
                self.preferences.audioBlocked = (error as? OutputTap.Failure)?.isPermissionError == true
                self.onError?(
                    "Couldn’t start system audio",
                    "Check Privacy & Security → Screen & System Audio Recording and your selected sound output. (\(error))"
                )
                return
            }
            self.lastSignalTime = self.now
            self.dropWindow = DropWindow()
            self.preferences.rememberSystemBeats = true
            self.preferences.audio = true
            self.configureAnalyzer()
        }
    }

    func frame(at t: Double) -> Frame {
        if let tourStart {
            let next = StyleTour.step(at: t - tourStart)
            if next != tour {
                if let next { tour = next } else { endTour() }
                updatePresentation()
            }
        }
        let p = preferences
        let local = p.source == .local
        if local {
            updateFilePlayback()
        } else {
            state.position =
                p.source.isExternal ? clock.value(t) : clock.value(t).truncatingRemainder(dividingBy: 20)
        }
        let playing = local ? player.playing : clock.advancing(at: t)
        if p.source.isExternal, current != nil {
            let name = p.source.rawValue
            state.source = playing ? name : name + (clock.playing ? " loading…" : " paused")
        }
        state.offset = p.offset - (p.source == .preview ? 0 : p.delay)
        let sample = local ? player.reading : (p.audio ? tap.reading : OutputTap.Reading())
        if p.audio && dropWindow.overloaded(sample.drops, at: t) {
            setSystemBeats(false)
            onError?(
                "Switched to lyric lighting",
                "Audio analysis fell behind. Sorivalo stopped capturing system audio to reduce load.")
        }
        let signal = (local || p.audio) && t - sample.signal < 0.5
        if p.audio {
            if !playing || signal { lastSignalTime = t }
            let silent = t - lastSignalTime > 6
            if p.missingSignal != silent { p.missingSignal = silent }
        }
        let tuning = Reactivity(p.sensitivity)
        let response: Double
        if !playing {
            response = 0
        } else if local && !signal {
            response = 0
        } else if signal {
            response = sample.rhythm.response(at: t, decay: p.decay.rate)
        } else {
            let elapsed =
                p.source.isExternal
                ? state.position + state.offset - (state.cue?.start ?? -100)
                : state.position.truncatingRemainder(dividingBy: 0.5)
            response = exp(-max(0, elapsed) * p.decay.rate)
        }
        state.pulse = tuning.pulse(response)
        if tap.spectrumEnabled && playing && (!local || signal) {
            state.updateBands(signal ? sample.levels : nil, tuning: tuning)
        } else {
            state.bands = .zero
        }
        state.reduced = motionReduced || p.reduceMotion
        if state.light == .coastline && playing && !state.reduced {
            state.coastline.record(time: state.position, bands: state.bands, pulse: state.pulse)
        }
        let mode =
            local
            ? "File audio"
            : p.source == .preview
                ? "Simulated beats" : signal ? "System beats" : p.audio ? "No audio signal" : "Lyric pulse"
        let shift = abs(state.offset) > 0.005 ? String(format: "   %+.2f s", state.offset) : ""
        state.status = (state.score.cues.isEmpty ? "" : quality + shift + "   ·   ") + mode
        return state
    }
}

extension ListeningSession {
    func openFiles(_ urls: [URL], autoplay: Bool = true) {
        guard urls.contains(where: LocalMetadata.accepts) else {
            onError?("Unsupported audio", "Choose an MP3, M4A, AAC, WAV, AIFF, FLAC or CAF file.")
            return
        }
        queue.replace(urls)
        startQueue(autoplay: autoplay)
    }

    func playLibrary(_ songs: [URL], startingAt index: Int, autoplay: Bool = true) {
        guard songs.indices.contains(index), LocalMetadata.accepts(songs[index]) else { return }
        queue.useLibrary(songs, startingAt: index)
        startQueue(autoplay: autoplay)
    }

    private func startQueue(autoplay: Bool) {
        if preferences.source == .local {
            selectFile(queue.index, play: autoplay)
        } else {
            preferences.source = .local
            if autoplay && current != nil { fileTransport(0) }
        }
    }

    private func localIdle() {
        state.track = Track(name: "Local files", artist: "Sorivalo", album: "", duration: 0)
        state.source = "Local files"
        preferences.notice = .library
        preferences.playing = false
        display(Score())
    }

    func selectFile(_ index: Int, play: Bool = true) {
        guard preferences.source == .local, queue.urls.indices.contains(index) else { return }
        localMetadata?.cancel()
        lookup?.cancel()
        localOverride = false
        localHasCover = false
        queue.select(index)
        let url = queue.urls[index]
        preferences.offset = 0
        onSleeve?(nil)
        do {
            let duration = try player.load(url)
            let track = Track(
                name: url.deletingPathExtension().lastPathComponent, artist: "", album: "", duration: duration)
            if selectedURL != url {
                preferences.songStyles = SongStyles.next(preferences)
                selectedURL = url
            }
            queue.duration = duration
            current = track
            state.track = track
            state.coastline = Coastline()
            state.position = 0
            display(Score())
            preferences.notice = .looking
            loadFileMetadata()
            if play { try player.play() }
            preferences.playing = player.playing
        } catch {
            if queue.duration == 0 {
                player.stop()
                current = nil
                localIdle()
            }
            fileError(error)
        }
    }

    private func loadFileMetadata() {
        localMetadata?.cancel()
        guard let url = queue.current, queue.duration > 0 else { return }
        if !localOverride { lookup?.cancel() }
        let duration = queue.duration
        let limit = preferences.resolution.coverLimit
        localMetadata = Task { [weak self] in
            let metadata = await LocalMetadata.read(url, duration: duration, limit: limit)
            guard !Task.isCancelled, let self, self.preferences.source == .local, self.queue.current == url
            else { return }
            self.current = metadata.track
            self.state.track = metadata.track
            self.localHasCover = metadata.sleeve != nil
            self.onSleeve?(metadata.sleeve)
            if self.localOverride {
                self.updatePresentation()
                return
            }
            if self.onlineLocal && metadata.lyrics.cues.isEmpty && !metadata.track.artist.isEmpty {
                self.display(metadata.lyrics)
                self.fetch(metadata.track)
            } else {
                self.finishLookup(metadata.lyrics)
            }
        }
    }

    private func fileError(_ error: Error) {
        preferences.playing = player.playing
        onError?("Local playback", error.localizedDescription)
    }

    func seekFile(_ time: Double) {
        guard preferences.source == .local, current != nil else { return }
        do {
            try player.seek(to: time)
            state.coastline = Coastline()
            queue.position = player.position
        } catch { fileError(error) }
    }

    private func fileTransport(_ direction: Int) {
        if direction != 0, let target = queue.adjacent(direction, wrap: true) {
            selectFile(target)
            return
        }
        guard current != nil else { return }
        do {
            if player.playing {
                player.pause()
            } else {
                try player.play()
            }
            preferences.playing = player.playing
        } catch { fileError(error) }
    }

    private func updateFilePlayback() {
        state.position = player.position
        if abs(queue.position - state.position) >= 0.2 || (!player.playing && queue.position != state.position)
        {
            queue.position = state.position
        }
        if preferences.playing != player.playing { preferences.playing = player.playing }
        state.source = player.playing ? "Local files" : "Local files paused"
    }
}
