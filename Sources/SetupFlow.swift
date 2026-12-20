import SwiftUI

/// The selected player can verify Automation without starting playback.
struct SetupFlow: View {
    @ObservedObject var p: Preferences
    let checkMusic: (PlaybackSource) async throws -> Void
    let finish: (PlaybackSource, Bool) -> Void
    @State private var step = Step.customize
    private enum Step: Equatable {
        case customize, source
        case checking(PlaybackSource, Bool)
        case failed(PlaybackSource, Bool, Issue)
    }
    private enum Issue {
        case denied, notInstalled, unavailable

        func title(_ player: PlaybackSource) -> String {
            switch self {
            case .denied: return "\(player.rawValue) needs Automation"
            case .notInstalled: return "\(player.rawValue) isn’t installed"
            case .unavailable: return "\(player.appName) didn’t respond"
            }
        }

        func help(_ player: PlaybackSource) -> String {
            switch self {
            case .denied:
                return "To follow songs and control playback, turn on \(player.appName) under Sorivalo in System Settings → Privacy & Security → Automation, then retry."
            case .notInstalled:
                return "Install the \(player.appName) app on this Mac, open it and sign in. You can also choose a different source."
            case .unavailable:
                return "Open \(player.appName) and try again. You don’t need to play a song."
            }
        }
    }

    var body: some View {
        Group {
            switch step {
            case .customize, .source:
                OnboardingView(p: p, startAtSource: step == .source) { source, wantsBeats in
                    guard source.isExternal else {
                        finish(source, false)
                        return
                    }
                    step = .checking(source, wantsBeats)
                }
            case .checking(let source, let beats):
                VStack(spacing: 20) {
                    ProgressView()
                    Text("Connecting to \(source.rawValue)").font(.title.bold())
                    Text("Allow Sorivalo to control \(source.appName) when macOS asks.")
                        .foregroundStyle(.secondary)
                }.task {
                    do {
                        try await checkMusic(source)
                        guard !Task.isCancelled else { return }
                        finish(source, beats)
                    } catch Music.Failure.permission {
                        guard !Task.isCancelled else { return }
                        p.setBlocked(true, for: source)
                        step = .failed(source, beats, .denied)
                    } catch Music.Failure.notInstalled {
                        step = .failed(source, beats, .notInstalled)
                    } catch {
                        step = .failed(source, beats, .unavailable)
                    }
                }
            case .failed(let source, let beats, let issue):
                VStack(spacing: 20) {
                    Image(systemName: issue == .denied ? "lock.circle" : source.symbol)
                        .font(.system(size: 55, weight: .light)).foregroundStyle(.orange)
                    Text(issue.title(source)).font(.title.bold())
                    Text(issue.help(source))
                        .frame(maxWidth: 460).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    HStack {
                        Button("Choose a different source") { step = .source }
                        if issue == .denied { PrivacyButton(audio: false) }
                        Button("Retry") { step = .checking(source, beats) }.buttonStyle(.borderedProminent)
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
