import CoreAudio
import Foundation

@MainActor
func testPermissions() {
    let suite = "RimlightAccess-" + UUID().uuidString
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
        next.setupComplete && !next.transportBlocked && !next.audio && !next.audioBlocked,
        "remember welcome completion without caching access or re-enabling capture")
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
