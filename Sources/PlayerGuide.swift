import SwiftUI

/// Keep the walkthrough independent of playback. Only clicks on the real
/// controls can change a setting or trigger a permission request.
enum GuideStep: Int, CaseIterable {
    case source, lyrics, lights, scene, timing, input, views

    init(page: ControlBar.Page) {
        switch page {
        case .type: self = .lyrics
        case .border: self = .lights
        case .orb: self = .scene
        case .sync: self = .timing
        }
    }

    var title: String {
        switch self {
        case .source: return "Play your music"
        case .lyrics: return "Choose a lyric style"
        case .lights: return "Light up the edges"
        case .scene: return "Pick a 3D scene"
        case .timing: return "Keep the words in sync"
        case .input: return "Follow the beat"
        case .views: return "Choose your view"
        }
    }

    func instructions(for source: PlaybackSource, blocked: Bool) -> String {
        switch self {
        case .source:
            return
                "Click the name on the left to switch music players. Use the buttons beside it to pause, play or skip."
        case .lyrics:
            return "Click Lyrics to try Drift, Paper Chorus or Messages. Close the menu to continue."
        case .lights:
            return
                "Click Lights to try DJ Bars or match the colors to the album cover. Close the menu to continue."
        case .scene:
            return
                "Click 3D to try Ferrofluid or Sound Lathe. Turn on Visualizer only to hide the words and album details."
        case .timing:
            return
                "Click Timing to move lyrics earlier or later. If a song has no timed lyrics, you’ll see why here."
        case .input:
            if source == .local {
                return
                    "Local music reacts to the beat automatically. Click the house to browse music or the list to see what’s next."
            }
            if source == .preview {
                return
                    "Preview uses a simulated beat. The waveform button becomes available when you choose Apple Music or Spotify."
            }
            if blocked {
                return
                    "The waveform button needs permission to follow the beat. You can review access in Settings or keep using lyric timing."
            }
            return
                "The waveform turns System Beats on or off. It follows all audio playing on your Mac. Leave it off to use lyric timing."
        case .views:
            return
                "Use the gear for settings, the two windows for a desktop overlay or the arrows for full screen. Replay this guide from the View menu."
        }
    }

    var next: Self? { Self(rawValue: rawValue + 1) }
    var previous: Self? { Self(rawValue: rawValue - 1) }
}

/// Collect bounds in the same layout pass as the toolbar, including when
/// changing source, loading a transcript or moving between displays.
struct GuideAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

extension View {
    @ViewBuilder
    func guideTarget(_ target: GuideStep, current: GuideStep?) -> some View {
        if let current {
            self.disabled(current != target)
                .anchorPreference(key: GuideAnchor.self, value: .bounds) { current == target ? $0 : nil }
        } else {
            self
        }
    }
}

struct PlayerGuide: View {
    @ObservedObject var p: Preferences
    let action: (Command) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var step: GuideStep = .source
    @State private var inspecting = false

    init(p: Preferences, start: GuideStep = .source, action: @escaping (Command) -> Void) {
        self.p = p
        self.action = action
        _step = State(initialValue: start)
    }

    private func advance() {
        if let next = step.next { step = next } else { action(.finishGuide) }
    }

    var body: some View {
        ControlBar(
            p: p, guide: step,
            onPanelChange: { open in
                if inspecting && !open { advance() }
                inspecting = open
            }, action: action
        )
        .fixedSize()
        .padding(.bottom, 27)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlayPreferenceValue(GuideAnchor.self) { anchor in
            GeometryReader { proxy in
                if let anchor, !inspecting {
                    let target = proxy[anchor].insetBy(dx: -5, dy: -4)
                    GuideSpotlight(
                        target: target, size: proxy.size, step: step,
                        instructions: step.instructions(
                            for: p.source, blocked: p.audioBlocked || p.transportBlocked),
                        reduced: reduced || p.reduceMotion,
                        back: { if let previous = step.previous { step = previous } },
                        advance: advance, skip: { action(.finishGuide) })
                }
            }
        }
        .onChange(of: p.source) { _, _ in if step == .source { advance() } }
        .preferredColorScheme(.dark)
    }
}

/// Cut the hole into the shade itself. Destination-out blending can also
/// erase the control beneath it when AppKit flattens the hosting layer.
private struct GuideShade: Shape {
    var target: CGRect

    var animatableData: AnimatablePair<CGPoint.AnimatableData, CGSize.AnimatableData> {
        get { .init(target.origin.animatableData, target.size.animatableData) }
        set {
            target.origin.animatableData = newValue.first
            target.size.animatableData = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: target, cornerSize: CGSize(width: 11, height: 11), style: .continuous)
        return path
    }
}

private struct GuideSpotlight: View {
    let target: CGRect
    let size: CGSize
    let step: GuideStep
    let instructions: String
    let reduced: Bool
    let back: () -> Void
    let advance: () -> Void
    let skip: () -> Void
    private let peach = SwiftUI.Color(nsColor: rgb(0xffc4a3))

    var body: some View {
        let width = min(352, size.width - 40)
        let left = min(max(20, target.midX - width / 2), size.width - width - 20)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        ZStack(alignment: .topLeading) {
            GuideShade(target: target)
                .fill(.black.opacity(0.66), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
            shape.strokeBorder(peach, lineWidth: 2)
                .frame(width: target.width, height: target.height)
                .position(x: target.midX, y: target.midY)
                .allowsHitTesting(false)
            card.frame(width: width)
                .frame(height: max(0, target.minY - 18), alignment: .bottom)
                .offset(x: left)
        }
        .frame(width: size.width, height: size.height)
        .animation(reduced ? nil : .easeInOut(duration: 0.2), value: step)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(GuideStep.allCases, id: \.rawValue) { item in
                    Capsule().fill(item.rawValue <= step.rawValue ? peach : .white.opacity(0.18))
                        .frame(width: 21, height: 3)
                }
                Spacer()
                Text("\(step.rawValue + 1) of \(GuideStep.allCases.count)")
                    .monospacedDigit().foregroundStyle(.secondary)
            }.font(.system(size: 12))
            VStack(alignment: .leading, spacing: 5) {
                Text(step.title).font(.custom("AvenirNext-Bold", size: 22))
                    .accessibilityAddTraits(.isHeader)
                Text(instructions)
                    .font(.system(size: 14)).lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            }.id(step)
            HStack(spacing: 16) {
                Button("Skip guide", action: skip).keyboardShortcut(.cancelAction)
                    .foregroundStyle(.secondary)
                Spacer()
                if step.previous != nil { Button("Back", action: back) }
                Button(action: advance) {
                    Text(step.next == nil ? "Done" : "Next")
                        .fontWeight(.semibold).foregroundStyle(.black)
                        .padding(.horizontal, 17).padding(.vertical, 8)
                        .background(peach, in: RoundedRectangle(cornerRadius: 8))
                }.keyboardShortcut(.defaultAction)
            }.buttonStyle(.plain)
        }
        .padding(20)
        .background(SwiftUI.Color(nsColor: rgb(0x201e26)), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13)) }
        .shadow(color: .black.opacity(0.32), radius: 16, y: 6)
    }
}
