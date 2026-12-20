import SwiftUI

/// Persistent options live here. The player popovers only hold controls that
/// people commonly change during a song.
@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    func show(_ preferences: Preferences, action: @escaping (Command) -> Void) {
        if window == nil {
            let settings = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 590, height: 482),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            settings.isReleasedWhenClosed = false
            settings.title = "Rimlight Settings"
            settings.level = .floating
            settings.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            settings.contentView = NSHostingView(rootView: SettingsView(p: preferences, action: action))
            settings.center()
            settings.setFrameAutosaveName("RimlightSettings")
            window = settings
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    @ObservedObject var p: Preferences
    let action: (Command) -> Void
    enum Tab: String, CaseIterable {
        case general = "General"
        case visuals = "Visuals"
        case lyrics = "Lyrics"
        case audio = "Audio"
        case performance = "Performance"
        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .visuals: return "photo.on.rectangle"
            case .lyrics: return "quote.bubble"
            case .audio: return "waveform"
            case .performance: return "speedometer"
            }
        }
    }
    @State private var tab: Tab = .general

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(Tab.allCases, id: \.self) { page in
                    Button {
                        tab = page
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: page.symbol).font(.system(size: 20, weight: .medium)).frame(
                                height: 23)
                            Text(page.rawValue).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(page == tab ? SwiftUI.Color.accentColor : .secondary)
                        .frame(width: 103, height: 56)
                        .background(
                            .white.opacity(page == tab ? 0.075 : 0), in: RoundedRectangle(cornerRadius: 10)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(page == tab ? .isSelected : [])
                }
            }.padding(.vertical, 10)
            Divider()
            Form {
                switch tab {
                case .general: general
                case .visuals: visuals
                case .lyrics: lyrics
                case .audio: audio
                case .performance: performance
                }
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .controlSize(.small)
        }.frame(width: 590, height: 482)
    }

    @ViewBuilder private var general: some View {
        Section("Playback") {
            Picker("Source", selection: $p.source) {
                ForEach(PlaybackSource.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            HStack {
                Button("Music library…") { action(.library) }
                Button("Add music folder…") { action(.addFolders) }
                Button("Open audio files…") { action(.openAudio) }
            }
            Text(
                "Your library remembers folders on this Mac. Choose a song to start playing it and queue the rest of the list."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Open Rimlight in", selection: $p.startup) {
                ForEach(LaunchView.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("Hide idle controls in full screen and Visualizer Only", isOn: $p.autoHide)
        }
        Section("Listening view") {
            Toggle("Hide the overlay when playback pauses", isOn: $p.hidePaused)
        }
        Section {
            Text(
                "Change lyric, light and 3D styles directly in the player. In desktop mode use the waveform menu to return to the listening window."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var visuals: some View {
        Section("Listening window and full screen") {
            BackgroundPicker(selection: $p.background)
            PalettePicker(p: p)
            Text("Album cover follows each song. The desktop overlay always stays transparent.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Section("Layout") {
            Toggle("Visualizer only", isOn: $p.visualizerOnly)
            Toggle("Show album and track details", isOn: $p.artwork).disabled(p.visualizerOnly)
            Text(
                "Press ⌘3 to switch between your listening layout and a centered 3D visual without lyrics or track details."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var algorithmInfo: String {
        if !p.estimate { return "Keep the whole line visible if individual word times are missing." }
        switch p.algorithm {
        case .adaptive:
            return "Uses syllables, punctuation and the pace of this song. Long notes can still drift."
        case .even: return "Gives every word the same amount of time within the estimated vocal span."
        case .length: return "Gives longer words more time within the estimated vocal span."
        }
    }

    @ViewBuilder private var lyrics: some View {
        Section("Synchronization") {
            LabeledContent("Current timing", value: p.timing)
            Toggle("Estimate missing word times", isOn: $p.estimate)
            Picker("Estimation method", selection: $p.algorithm) {
                ForEach(WordAlgorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.disabled(!p.estimate)
            Text(algorithmInfo).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Section("Lyric sources") {
            Toggle("Look up missing lyrics for local files online", isOn: $p.onlineLocal)
            Toggle("Check AMLL for extra word timing", isOn: $p.community)
            Text(
                "LRCLIB receives song title, artist, album and duration. Enabling AMLL also sends the title and primary artist to api.amll.dev."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Import LRC or TTML…") { action(.importFile) }
                Button("Reload lyrics") { action(.reload) }
            }.disabled(p.source == .preview)
        }
    }

    @ViewBuilder private var audio: some View {
        Section("Lighting input") {
            Toggle(
                p.connecting ? "Connecting to system audio…" : "Use system beats",
                isOn: Binding(get: { p.audio }, set: { _ in action(.audio) })
            )
            .disabled(p.source != .apple || p.connecting)
            Text(
                p.source == .local
                    ? "Local files drive the visuals directly. System audio capture is off."
                    : p.source == .apple
                        ? "Analyzes all Mac audio locally. Off uses lyric cues. Capture starts off each time you launch Rimlight."
                        : "Switch to Apple Music in General to use system beats. Preview uses a simulated rhythm."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SensitivityControl(value: $p.sensitivity)
            Text("Higher sensitivity brings out softer drums and hi-hats across lights and 3D visuals.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Pulse decay", selection: $p.decay) {
                ForEach(PulseDecay.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        }
        Section("Output delay") {
            HStack {
                Slider(value: $p.delay, in: 0...0.8, step: 0.01).accessibilityLabel("Lyric delay")
                Text("\(Int((p.delay*1000).rounded())) ms").monospacedDigit().frame(
                    width: 55, alignment: .trailing)
                Button("Reset") { p.delay = 0 }
            }
            Text(
                "Delay lyrics for Bluetooth headphones or speakers. This applies to every song. Use Timing in the player for a correction on one track."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var performance: some View {
        Section("Rendering") {
            Picker("Frame rate", selection: $p.lightweight) {
                Text("Lightweight · 30 fps").tag(true)
                Text("Smooth · 60 fps").tag(false)
            }
            Picker("Render resolution", selection: $p.resolution) {
                ForEach(RenderResolution.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Text(p.resolution.details).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Reduce motion", isOn: $p.reduceMotion)
            Text("The macOS Reduce Motion setting is always respected.").foregroundStyle(.secondary)
        }
        Section("Playback stability") {
            Text(
                "If playback skips, lower the resolution or turn off system beats. Lighting will still follow lyric cues."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Use Economy at 30 fps and stop capture") {
                p.lightweight = true
                p.resolution = .economy
                if p.audio { action(.audio) }
            }.disabled(p.connecting || (p.lightweight && p.resolution == .economy && !p.audio))
        }
    }
}
