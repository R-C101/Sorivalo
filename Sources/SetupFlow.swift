import SwiftUI

/// Only the selected source can require access. In particular, an idle Music
/// player is sufficient to verify Automation without starting playback.
struct SetupFlow: View {
    @ObservedObject var p: Preferences
    let checkMusic: () async throws -> Void
    let finish: (PlaybackSource, Bool) -> Void
    @State private var step = Step.customize
    @State private var beats = false
    private enum Step { case customize, source, checking, denied, unavailable }

    var body: some View {
        Group {
            switch step {
            case .customize, .source:
                OnboardingView(p: p, startAtSource: step == .source) { source, wantsBeats in
                    guard source == .apple else {
                        finish(source, false)
                        return
                    }
                    beats = wantsBeats
                    step = .checking
                }
            case .checking:
                VStack(spacing: 20) {
                    ProgressView()
                    Text("Connecting to Apple Music").font(.title.bold())
                    Text("Allow Rimlight to control Music when macOS asks.").foregroundStyle(.secondary)
                }.task {
                    do {
                        try await checkMusic()
                        guard !Task.isCancelled else { return }
                        p.musicBlocked = false
                        finish(.apple, beats)
                    } catch Music.Failure.permission {
                        p.musicBlocked = true
                        step = .denied
                    } catch { step = .unavailable }
                }
            case .denied, .unavailable:
                VStack(spacing: 20) {
                    Image(systemName: step == .denied ? "lock.circle" : "music.note")
                        .font(.system(size: 55, weight: .light)).foregroundStyle(.orange)
                    Text(step == .denied ? "Apple Music needs Automation" : "Music didn’t respond")
                        .font(.title.bold())
                    Text(
                        step == .denied
                            ? "Rimlight needs access to read the current song and control playback. Turn on Music under Rimlight in System Settings → Privacy & Security → Automation, then retry."
                            : "Open Music and try again. You don’t need to play a song."
                    )
                    .frame(maxWidth: 460).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    HStack {
                        Button("Choose a different source") { step = .source }
                        if step == .denied { PrivacyButton(audio: false) }
                        Button("Retry") { step = .checking }.buttonStyle(.borderedProminent)
                    }.controlSize(.large)
                }
            }
        }.frame(width: OnboardingView.size.width, height: OnboardingView.size.height)
    }
}

struct PrivacyButton: View {
    let audio: Bool
    var body: some View {
        Button("Open Privacy Settings") {
            let pane = audio ? "Privacy_ScreenCapture" : "Privacy_Automation"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
