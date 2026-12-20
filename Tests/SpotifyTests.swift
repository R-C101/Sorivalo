import Cocoa

func testSpotify() throws {
    let reply = NSAppleEventDescriptor.list()
    for (i, field) in [
        NSAppleEventDescriptor(string: "Afterglow"), .init(string: "Low Orbit"),
        .init(string: "Horizon"), .init(int32: 214_580), .init(double: 11.625), .init(boolean: false),
    ].enumerated() {
        reply.insert(field, at: i + 1)
    }
    let paused = try Music.snapshot(from: reply, at: 35, source: .spotify)
    expect(
        paused.track.duration == 214.58 && paused.position == 11.625 && !paused.playing
            && paused.sampledAt == 35 && paused.track.name == "Afterglow",
        "Spotify converts millisecond duration while retaining position in seconds")
    do {
        _ = try Music.snapshot(from: .list(), at: 37, source: .spotify)
        expect(false, "empty Spotify response must be idle")
    } catch Music.Failure.idle {
        expect(true, "stopped Spotify player has no track")
    }
    expect(
        SpotifyCover.allows(URL(string: "https://i.scdn.co/image/abc")!)
            && SpotifyCover.allows(URL(string: "https://image-cdn-ak.spotifycdn.com/image/abc")!),
        "Spotify artwork accepts HTTPS image hosts")
    let rejected = [
        "http://i.scdn.co/image/abc", "https://i.scdn.co.example.org/image/abc",
        "https://i.scdn.co@localhost/abc", "https://i.scdn.co:8000/image/abc",
        "https://badspotifycdn.com/image/abc", "file:///tmp/cover.jpg",
    ]
    expect(
        rejected.allSatisfy { !SpotifyCover.allows(URL(string: $0)!) },
        "Spotify artwork rejects local, insecure and unrelated URLs")

    guard CommandLine.arguments.contains("--scripts"), let id = PlaybackSource.spotify.bundleID,
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
    else { return }
    for script in Music.spotifyScripts {
        var problem: NSDictionary?
        let ok = script?.compileAndReturnError(&problem) == true
        expect(ok, "Spotify script compilation \(problem?.description ?? "")")
    }
}

/// Opt-in smoke test. Uses the regular session, including its normal cover
/// and LRCLIB requests, without sending transport commands or capturing audio.
@MainActor
func testSpotifyPlayback() async throws {
    let suite = "SorivaloSpotify-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let p = Preferences(defaults: store)
    p.source = .spotify
    let session = ListeningSession(p)
    defer { session.stop() }
    var hasCover = false
    session.onSleeve = { hasCover = $0 != nil }
    session.apply()
    for _ in 0..<100 {
        try await Task.sleep(for: .milliseconds(150))
        let frame = session.frame(at: CACurrentMediaTime())
        if frame.track.duration > 0 && hasCover && !frame.score.cues.isEmpty { break }
    }
    let first = session.frame(at: CACurrentMediaTime())
    guard first.track.duration > 0, first.source.hasPrefix("Spotify") else {
        throw Music.Failure.idle
    }
    try await Task.sleep(for: .milliseconds(900))
    let latest = session.frame(at: CACurrentMediaTime())
    expect(!p.audio && !p.transportBlocked, "live Spotify session without audio capture")
    print(
        "Live Spotify playback", p.playing, "advanced", latest.position > first.position,
        "cover", hasCover, "timing", latest.score.quality, "cue count", latest.score.cues.count)
    p.source = .preview
    session.apply()
    try await Task.sleep(for: .milliseconds(550))
    expect(session.frame(at: CACurrentMediaTime()).track == .sample, "switching away cancels Spotify polling")
}
