import Cocoa

func expect(_ assertion: @autoclosure () -> Bool, _ name: String) {
    if !assertion() { fatalError("Failed \(name)") }
    print("OK  \(name)")
}
let line = Score.lrc("[00:01.00][00:09.00]Light the sky\n[00:03.15]\n[00:14.00]Go\n[offset:100]", duration: 36)
expect(
    line.cues.count == 7 && line.cue(at: 0.89) == nil && line.cue(at: 0.91)?.text == "Light",
    "repeated lines, offset and intro")
expect(line.cue(at: 8.1) == nil && line.cue(at: 30) == nil, "clear during breaks")
expect(line.cue(at: 9)?.text == "Light" && line.quality == "Estimated words", "line interpolation")
let yaml = """
    version: '1.0'
    lines:
      - text: 'Wide awake'
        start_ms: 920
        words:
          - text: 'Wide '
            start_ms: 920
            end_ms: 1300
          - text: "awake"
            start_ms: 1470
            end_ms: 2010
    """
let measured = Score.words(yaml)
expect(
    measured?.cue(at: 1.46) == nil && measured?.cue(at: 1.47)?.text == "awake"
        && measured?.quality == "Word timing", "word boundaries")
let flush = yaml.components(separatedBy: "\n").map { $0.hasPrefix("  ") ? String($0.dropFirst(2)) : $0 }.joined(
    separator: "\n")
expect(Score.words(flush)?.cues == measured?.cues, "indentless YAML sequences")
let r = Record(
    trackName: "Afterglow", artistName: "Low Orbit", albumName: "Horizon", duration: 20,
    syncedLyrics: "[00:00]Wide awake", hasWordSync: true, lyricsfile: yaml)
expect(Lyrics.match([r], .sample).cues == measured?.cues, "prefer real words")
expect(
    Lyrics.match([r], Track(name: "Afterglow", artist: "Low Orbit", album: "Horizon", duration: 92)).cues
        .isEmpty, "reject wrong duration")
var clock = PlaybackClock()
clock.set(4.1, at: 1, running: true, reset: true)
expect(abs(clock.value(2.5) - 5.6) < 0.0001, "interpolate between reads")
clock.set(2, at: 3, running: true, reset: false)
expect(clock.value(3) == 2, "seek backwards")
clock.set(3, at: 4, running: false, reset: false)
expect(clock.value(888) == 3, "pause")

clock.toggle(at: 5)
clock.toggle(at: 5.2)
expect(abs(clock.value(90) - 3.2) < 0.0001 && !clock.playing, "instant transport toggles preserve the playhead")

func hits(_ frequency: Double, pulses: Bool) -> Int {
    var detector = RhythmDetector(rate: 48000)
    var count = 0
    for i in 0..<200 {
        let values: [Float] = (0..<480).map { n in
            let t = Double(i * 480 + n) / 48000
            return pulses && i % 50 >= 9 ? 0 : Float(0.12 * sin(2 * Double.pi * frequency * t))
        }
        let before = detector.rhythm.bass.time
        values.withUnsafeBufferPointer {
            detector.feed($0, endingAt: Double(i + 1) * 0.01, tuning: Reactivity())
        }
        if detector.rhythm.bass.time > before { count += 1 }
    }
    return count
}
expect(hits(80, pulses: true) == 4, "four kicks in two seconds")
expect(hits(80, pulses: false) == 1, "steady bass fires only on attack")
expect(hits(4000, pulses: true) == 0, "treble stays out of the bass lane")
expect(hits(0, pulses: false) == 0, "silence")
if CommandLine.arguments.contains("--scripts") {
    for script in [Music.query, Music.cover, Music.accessCheck]
        + Music.Action.allCases.map({ NSAppleScript(source: $0.source) })
    {
        var problem: NSDictionary?
        let ok = script?.compileAndReturnError(&problem) == true
        expect(ok, "AppleScript compilation \(problem?.description ?? "")")
    }
}
func loudest(_ frequency: Double) -> Int {
    let analyser = Spectrum(rate: 48000)
    let signal = (0..<2048).map { Float(0.15 * sin(2 * Double.pi * frequency * Double($0) / 48000)) }
    for start in stride(from: 0, to: 2048, by: 256) {
        signal[start..<(start + 256)].withUnsafeBufferPointer { analyser.feed($0) }
    }
    let peak = analyser.levels.max()
    return (0..<32).first { analyser.levels[$0] == peak }!
}
expect(
    loudest(94) < loudest(900) && loudest(900) < loudest(8500),
    "frequency bands distinguish bass, midrange and treble")
expect(line.cue(at: 1)?.row != line.cue(at: 9)?.row, "repeated lines retain distinct identities")
runLyricsTests()
runSceneTests()
testWordMotion()

let reply = NSAppleEventDescriptor.list()
for (i, field) in [
    NSAppleEventDescriptor(string: "Afterglow"), .init(string: "Low Orbit"),
    .init(string: "Horizon"), .init(double: 20), .init(double: 3.25), .init(boolean: true),
].enumerated() {
    reply.insert(field, at: i + 1)
}
let snapshot = try Music.snapshot(from: reply, at: 123)
expect(
    snapshot.track == .sample && snapshot.position == 3.25 && snapshot.sampledAt == 123 && snapshot.playing,
    "decode Music response")
runReactionTests()
runPresentationTests()
runResolutionTests()

testStyles()
testPermissions()
testRememberedBeats()
try testLaunchCue()
testProjectLinks()
try await testDownloads()
try testSpotify()
try await testQuietFallback()
if CommandLine.arguments.contains("--spotify-live") { try await testSpotifyPlayback() }
if CommandLine.arguments.contains("--metal") {
    try testMetal()
    testRenderLifetime()
    testWelcomeTitle()
    try testPlayerGuide()
}
runQueueTests()
try await testLibrary()
if CommandLine.arguments.contains("--sample") {
    let sample = URL(fileURLWithPath: "Samples/First Light.mp3")
    try await runLocalIntegrationTests(sample)
    try await LocalPlayer.verifyOffline(sample)
    let vocal = URL(fileURLWithPath: "Samples/House Of The Rising Sun.mp3")
    let performance = await LocalMetadata.read(vocal, duration: 20.6, limit: 384)
    expect(performance.track.artist == "HoliznaCC0", "vocal sample identifies the performer")
    expect(
        performance.lyrics.hasWordTiming && performance.lyrics.cue(at: 3.4)?.text == "house"
            && performance.lyrics.cue(at: 19.8)?.text == "boy",
        "vocal sample has word cues relative to the excerpt")
    try await LocalPlayer.verifyOffline(vocal)
}
if let i = CommandLine.arguments.firstIndex(of: "--local"), i + 1 < CommandLine.arguments.count {
    let file = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    try await LocalPlayer.verifyOffline(file)
}
