import CoreAudio
import Foundation

@MainActor
func testPermissions() {
    let suite = "SorivaloAccess-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let p = Preferences(defaults: store)
    expect(!p.setupComplete && !p.audio && !p.canStartBeats, "first launch is silent with no capture")
    p.source = .apple
    expect(p.canStartBeats && !p.transportBlocked, "Apple Music can request optional capture")
    p.audioBlocked = true
    expect(!p.canStartBeats && !p.transportBlocked, "audio denial leaves Music transport available")
    p.audioBlocked = false
    p.setBlocked(true, for: .apple)
    expect(!p.canStartBeats && p.transportBlocked, "Automation denial disables controls that require Music")
    p.source = .spotify
    expect(p.canStartBeats && !p.transportBlocked, "Music denial does not block Spotify")
    p.setBlocked(true, for: .spotify)
    expect(!p.canStartBeats && p.transportBlocked, "Spotify requires its own Automation grant")
    p.setBlocked(false, for: .spotify)
    p.source = .apple
    expect(p.transportBlocked, "allowing Spotify leaves Music denial intact")
    p.source = .local
    expect(!p.canStartBeats && !p.transportBlocked, "local playback is independent of both permissions")
    p.source = .preview
    expect(!p.canStartBeats && !p.transportBlocked, "preview needs no permissions")
    p.setupComplete = true
    let next = Preferences(defaults: store)
    next.source = .apple
    expect(
        next.setupComplete && next.transportBlocked && !next.audio && !next.audioBlocked,
        "remember Music denial across launch without enabling capture")
    next.source = .spotify
    expect(!next.transportBlocked, "Spotify access is independent across launch")
    next.setBlocked(false, for: .apple)
    next.setBlocked(true, for: .spotify)
    next.audioBlocked = true
    let retry = Preferences(defaults: store)
    expect(
        retry.transportBlocked && retry.audioBlocked, "remember Spotify and system audio denials independently")
    retry.source = .apple
    expect(!retry.transportBlocked && !retry.canStartBeats, "successful Music retry clears only Music denial")
    retry.audioBlocked = false
    let allowed = Preferences(defaults: store)
    expect(allowed.canStartBeats && !allowed.audio, "remember cleared denials without starting capture")
    expect(
        OutputTap.Failure(code: kAudioDevicePermissionsError).isPermissionError
            && !OutputTap.Failure(code: kAudioHardwareBadDeviceError).isPermissionError,
        "distinguish audio permission and device errors")
    var boundary = DropWindow()
    expect(
        !boundary.overloaded(0, at: 0) && !boundary.overloaded(7, at: 1.99)
            && boundary.overloaded(13, at: 2.01), "catch drop bursts across a two-second boundary")
    var drops = DropWindow()
    let clear = (0...50).allSatisfy { !drops.overloaded(UInt32($0), at: Double($0)) }
    expect(clear && drops.overloaded(65, at: 50.3), "only concentrated drops disable capture")
}

private final class TestAudioInput: SystemAudioInput {
    var spectrumEnabled = false
    var reading = OutputTap.Reading()
    var starts = 0
    var stops = 0
    var completion: (@MainActor (Error?) -> Void)?

    func setSensitivity(_ value: Double) {}
    func start(completion: @escaping @MainActor (Error?) -> Void) {
        starts += 1
        self.completion = completion
    }
    func stop() { stops += 1 }
}

@MainActor
func testRememberedBeats() {
    let suite = "SorivaloBeats-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let p = Preferences(defaults: store)
    let tap = TestAudioInput()
    let session = ListeningSession(p, tap: tap)
    p.source = .apple
    session.apply()
    expect(tap.starts == 0 && !p.rememberSystemBeats, "fresh install waits for opt-in")
    session.toggleAudio()
    expect(tap.starts == 1 && !p.rememberSystemBeats && p.connecting, "pending opt-in is not saved")
    tap.completion?(nil)
    expect(p.audio && p.rememberSystemBeats, "save successful opt-in")
    let before = tap.stops
    session.stop()
    expect(!p.audio && tap.stops == before + 1 && p.rememberSystemBeats, "quit stops capture and keeps choice")

    let next = Preferences(defaults: store)
    let restored = ListeningSession(next, tap: tap)
    defer { restored.stop() }
    expect(!next.audio && !next.connecting, "saved choice alone never reports live capture")
    restored.apply()
    restored.apply()
    restored.setSystemBeats(true, retry: true)
    expect(next.connecting && tap.starts == 2, "relaunch opens one tap even if setup also requests beats")
    tap.completion?(nil)
    expect(next.audio, "relaunch restores beats")
    for source in [PlaybackSource.local, .preview] {
        next.source = source
        restored.apply()
        expect(!next.audio && !next.connecting && tap.starts == 2, "no system capture in \(source.rawValue)")
    }
    next.source = .spotify
    restored.apply()
    expect(next.connecting && tap.starts == 3, "Spotify restores the shared choice")
    let pending = tap.completion
    restored.setSystemBeats(false)
    pending?(nil)
    expect(!next.audio && !next.rememberSystemBeats, "late callback cannot undo opt-out")
    next.source = .apple
    restored.apply()
    expect(tap.starts == 3 && !Preferences(defaults: store).rememberSystemBeats, "off stays off")
    restored.toggleAudio()
    tap.completion?(nil)
    restored.toggleAudio()
    expect(!next.audio && !next.rememberSystemBeats, "manual disable clears successful opt-in")
    restored.toggleAudio()
    tap.completion?(nil)
    next.source = .spotify
    restored.apply()
    tap.completion?(OutputTap.Failure(code: kAudioDevicePermissionsError))
    expect(
        next.audioBlocked && !next.audio && !next.rememberSystemBeats,
        "denial prevents future automatic attempts")
    let denied = Preferences(defaults: store)
    expect(denied.audioBlocked && !denied.canStartBeats, "show retry after a denied audio grant on relaunch")
    let attempts = tap.starts
    restored.apply()
    expect(tap.starts == attempts, "a failed connection never loops")

    next.audioBlocked = false
    next.rememberSystemBeats = true
    next.setBlocked(true, for: .apple)
    next.source = .apple
    restored.apply()
    expect(next.transportBlocked && tap.starts == attempts, "saved player denial prevents automatic capture")
    restored.confirmedPlayerAccess(.spotify)
    expect(next.transportBlocked && tap.starts == attempts, "a late grant cannot reconnect a different player")
    restored.confirmedPlayerAccess(.apple)
    expect(!next.transportBlocked && tap.starts == attempts + 1, "confirmed access restores saved beats once")
    tap.completion?(nil)
    expect(next.audio && !Preferences(defaults: store).transportBlocked, "cleared player denial survives quit")
}
