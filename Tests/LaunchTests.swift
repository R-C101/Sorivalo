import AVFAudio
import Cocoa
import SwiftUI

@MainActor
func testLaunchCue() throws {
    let wave = LaunchCue.wave()
    let audio = try AVAudioPlayer(data: wave)
    expect(abs(audio.duration - LaunchCue.duration) < 0.001 && audio.duration < 2, "short playable launch cue")
    let samples = (0...1550).map { abs(LaunchCue.sample(Double($0) / 1000)) }
    expect(
        samples.first == 0 && samples.last == 0 && samples.max()! < 0.75, "launch cue fades without clipping")
    expect(LaunchCue.bass(0.13) > 0.8 && LaunchCue.shimmer(0.46) > 0.8, "title follows both attacks")
    let suite = "LaunchTest-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults: store)
    expect(prefs.launchStyle == .sound, "title and sound on first launch")
    prefs.launchStyle = .silent
    expect(Preferences(defaults: store).launchStyle == .silent, "remember silent launch")
    prefs.launchStyle = .off
    expect(Preferences(defaults: store).launchStyle == .off, "remember skipped title")
    guard CommandLine.arguments.contains("--title-frames") else { return }
    try wave.write(to: URL(fileURLWithPath: ".build/Launch.wav"))
    for i in 0..<93 {
        try autoreleasepool {
            let image = bitmap(1100, 690) { c in
                LaunchTitle.paint(c, in: CGRect(x: 0, y: 0, width: 1100, height: 690), time: Double(i) / 60)
            }
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
                to: URL(fileURLWithPath: ".build/title-\(i).png"))
        }
    }
}

/// Exercise the actual first-run host. SwiftUI must leave the cover above its
/// own content during layout and reveal the setup flow on dismissal.
@MainActor
func testWelcomeTitle() {
    let suite = "WelcomeTitle-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let prefs = Preferences(defaults: store)
    let welcome = NSHostingView(
        rootView: SetupFlow(
            p: prefs, checkMusic: { _ in }, finish: { _, _ in }))
    let rect = NSRect(origin: .zero, size: OnboardingView.size)
    let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = LaunchTitle.container(for: welcome, size: rect.size)
    window.contentView = host
    let title = LaunchTitle.present(over: host, style: .silent, reduced: false)
    host.layoutSubtreeIfNeeded()
    expect(
        host.subviews.last === title && title?.frame == host.bounds && welcome.frame == host.bounds,
        "title covers first-run setup")
    title?.dismiss()
    expect(
        host.subviews.last === welcome && !prefs.setupComplete, "dismissal leaves setup and permissions intact")
}
