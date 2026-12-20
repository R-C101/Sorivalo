import Cocoa

private actor SimulatedPlayer: ExternalPlayer {
    var result: Result<Music.Snapshot, Music.Failure> = .failure(.idle)
    func set(_ value: Result<Music.Snapshot, Music.Failure>) { result = value }
    func read(for source: PlaybackSource) throws -> Music.Snapshot { try result.get() }
    func artworkData(for source: PlaybackSource) -> Data? { nil }
    func checkAutomation(for source: PlaybackSource) throws {}
    func automationAllowed(for source: PlaybackSource) -> Bool { true }
    func perform(_ action: Music.Action, for source: PlaybackSource) throws { _ = try result.get() }
}

@MainActor
func testQuietFallback() async throws {
    let ad = NSAppleEventDescriptor.list()
    ad.insert(.init(string: "spotify:ad"), at: 1)
    do {
        _ = try Music.snapshot(from: ad, at: 0, source: .spotify)
        expect(false, "Spotify ad must skip lyrics")
    } catch Music.Failure.intermission {
        expect(true, "recognize Spotify ad without reading its artwork or lyrics")
    }
    for source in [PlaybackSource.apple, .spotify] {
        let suite = "Fallback-" + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let p = Preferences(defaults: store)
        p.source = source
        p.orb = .lava
        p.lyrics = .messages
        let player = SimulatedPlayer()
        let session = ListeningSession(p, music: player) { track, _ in
            switch track.name {
            case "Plain": return Score(plain: "Untimed text")
            case "Offline": throw URLError(.notConnectedToInternet)
            case "Instrumental": return Score()
            default: return demo
            }
        }
        defer { session.stop() }
        var alerted = false
        session.onError = { _, _ in alerted = true }
        p.changed = { [weak session] in session?.apply() }
        session.apply()
        func waitUntil(_ test: () -> Bool) async throws {
            for _ in 0..<200 {
                if test() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw URLError(.timedOut)
        }
        func frame() -> Frame { session.frame(at: CACurrentMediaTime()) }
        func song(_ name: String, notice: PlaybackNotice?) async throws {
            let track = Track(name: name, artist: "Test", album: "", duration: 20)
            await player.set(
                .success(.init(track: track, position: 2, playing: true, sampledAt: CACurrentMediaTime())))
            session.reload()
            try await waitUntil { frame().track == track && p.notice == notice }
        }
        try await waitUntil { p.notice == .play(source) }
        expect(frame().visualizerOnly && !p.visualizerOnly, "idle player quietly centers the selected scene")
        try await song("Plain", notice: .plain)
        expect(
            frame().visualizerOnly && p.transcript == "Untimed text", "plain text remains readable on demand")
        p.autoVisuals = false
        expect(!frame().visualizerOnly && frame().showArtwork, "opting out retains artwork")
        p.autoVisuals = true
        p.chooseOrb(.off)
        expect(frame().orb == .off && !frame().visualizerOnly, "fallback respects disabled 3D")
        p.chooseOrb(.lava)
        try await song("Offline", notice: .offline)
        expect(frame().visualizerOnly && p.transcript.isEmpty, "network failure clears old transcript")
        try await song("Instrumental", notice: .missing)
        expect(frame().orb == .lava && !frame().showArtwork && frame().lyrics == .off, "no match keeps scene")
        try await song("Timed", notice: nil)
        expect(!frame().visualizerOnly && frame().lyrics == .messages, "new timed song restores lyric style")
        if source == .spotify {
            await player.set(.failure(.intermission))
            session.reload()
            try await waitUntil { p.notice == .intermission }
            expect(frame().visualizerOnly && frame().score.cues.isEmpty, "ad clears previous lyrics")
        }
        await player.set(.failure(.unavailable(-1712, "Apple event timed out")))
        session.transport(0)
        try await waitUntil { p.notice == .check(source) }
        expect(
            frame().visualizerOnly && !alerted && p.notice?.text.contains(source.rawValue) == true,
            "player timeout uses a brief source-specific hint without an alert")
        try await song("Resumed", notice: nil)
        expect(!frame().visualizerOnly && frame().showArtwork, "reconnecting restores the listening layout")
        p.visualizerOnly = true
        try await song("Timed again", notice: nil)
        expect(frame().visualizerOnly, "explicit visualizer mode survives timing changes")
    }
}
