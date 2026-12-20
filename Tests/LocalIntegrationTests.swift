import Cocoa

@MainActor
func runLocalIntegrationTests(_ file: URL) async throws {
    let labels = ["First Light", "Rimlight", "Window Studies"]
    let metadata = await LocalMetadata.read(file, duration: 12, limit: 384)
    let track = metadata.track
    expect([track.name, track.artist, track.album] == labels, "read MP3 title, artist and album tags")
    expect(metadata.sleeve?.cover.width == 384, "extract and downsample the embedded MP3 cover")
    expect(
        metadata.lyrics.hasWordTiming && metadata.lyrics.cue(at: 4.7)?.text == "stars",
        "read a matching enhanced LRC sidecar")
    let suite = "RimlightLocalTest-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults: store)
    let session = ListeningSession(prefs)
    prefs.changed = { [weak session] in session?.apply() }
    defer { session.stop() }
    var errors = [String]()
    session.onError = { title, _ in errors.append(title) }
    session.apply()
    session.playLibrary([file, file], startingAt: 1, autoplay: false)
    expect(prefs.queue.index == 1 && prefs.queue.duration > 11.9, "library opens selected row on source change")
    session.openFiles([file, file], autoplay: false)
    expect(
        prefs.source == .local && prefs.queue.duration > 11.9 && !prefs.playing,
        "opening without autoplay prepares the file silently")
    expect(
        !prefs.audio && !prefs.onlineLocal && !prefs.connecting,
        "local playback defaults to no capture and no network lookup")
    for _ in 0..<100 {
        if prefs.timing.contains("Local LRC") { break }
        try await Task.sleep(for: .milliseconds(20))
    }
    session.seekFile(8.5)
    let gap = session.frame(at: 0)
    expect(
        gap.cue == nil && gap.visualCue?.text == "glow", "seek into instrumental gap holds the last local word")
    session.seekFile(9.1)
    expect(session.frame(at: 0).cue?.text == "And", "seek follows precise local word times")
    session.selectFile(1, play: false)
    expect(prefs.queue.index == 1 && prefs.queue.position == 0, "switching queued songs resets the playhead")
    prefs.source = .preview
    try await Task.sleep(for: .milliseconds(120))
    expect(
        session.frame(at: 0).track == .sample && prefs.timing.contains("Preview"),
        "discard stale metadata after switching source")
    prefs.source = .local
    expect(!prefs.playing && prefs.queue.index == 1, "returning to a queue stays paused")
    let reloaded = Preferences(defaults: store)
    expect(reloaded.source == .local && reloaded.queue.current == nil, "persist source without saving paths")
    expect(errors.isEmpty, "local session completes without playback errors")
}

@MainActor
func runQueueTests() {
    let queue = LocalQueue()
    let urls = ["first.MP3", "readme.txt", "second.flac", "third.aiff"].map {
        URL(fileURLWithPath: "/tmp/" + $0)
    }
    queue.replace(urls)
    expect(queue.urls == [urls[0], urls[2], urls[3]], "drop filters unrelated files and preserves order")
    expect(
        queue.adjacent(-1, wrap: true) == 2 && queue.adjacent(1, wrap: false) == 1,
        "manual previous wraps around")
    queue.select(2)
    expect(queue.adjacent(1, wrap: false) == nil, "queue ends after the final file")
    expect(
        !LocalMetadata.accepts(URL(string: "https://example.com/test.mp3")!), "remote URLs are not local audio")
}
