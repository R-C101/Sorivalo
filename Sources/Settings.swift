import SwiftUI

struct WordMotionPicker: View {
    @ObservedObject var p: Preferences
    var body: some View {
        Picker("Transition", selection: $p.wordMotion) {
            ForEach(WordMotion.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }
}

/// Persistent options live here. The player popovers only hold controls that
/// people commonly change during a song.
@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    private let selection = SettingsSelection()
    func hide() { window?.orderOut(nil) }

    func show(_ preferences: Preferences, tab: SettingsTab? = nil, action: @escaping (Command) -> Void) {
        if let tab { selection.tab = tab }
        if window == nil {
            let settings = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 590, height: 558),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            settings.isReleasedWhenClosed = false
            settings.title = "Sorivalo Settings"
            settings.level = .floating
            settings.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            settings.contentView = NSHostingView(
                rootView: SettingsView(p: preferences, action: action, selection: selection))
            settings.center()
            settings.setFrameAutosaveName("RimlightSettings")
            window = settings
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

enum SettingsTab: String, CaseIterable {
    case general = "General"
    case visuals = "Visuals"
    case lyrics = "Lyrics"
    case audio = "Audio"
    case performance = "Performance"
    case support = "Support"
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .visuals: return "photo.on.rectangle"
        case .lyrics: return "quote.bubble"
        case .audio: return "waveform"
        case .performance: return "speedometer"
        case .support: return "questionmark.circle"
        }
    }
}

private final class SettingsSelection: ObservableObject {
    @Published var tab = SettingsTab.general
}

private struct SettingsView: View {
    @ObservedObject var p: Preferences
    let action: (Command) -> Void
    @ObservedObject var selection: SettingsSelection
    private var tab: SettingsTab { selection.tab }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(SettingsTab.allCases, id: \.self) { page in
                    Button {
                        selection.tab = page
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: page.symbol).font(.system(size: 20, weight: .medium)).frame(
                                height: 23)
                            Text(page.rawValue).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(page == tab ? SwiftUI.Color.accentColor : .secondary)
                        .frame(width: 89, height: 56)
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
                case .support: SupportView(links: .current, action: action)
                }
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .controlSize(.small)
        }.frame(width: 590, height: 558)
    }

    @ViewBuilder private var general: some View {
        Section("Playback") {
            Picker("Source", selection: $p.source) {
                ForEach(PlaybackSource.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if p.transportBlocked {
                musicPermission
            } else if p.source == .spotify {
                hint(
                    "Play a song in the Spotify desktop app on this Mac. Sorivalo can’t follow the web player.")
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
            Picker("On launch", selection: $p.launchStyle) {
                ForEach(LaunchStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Open Sorivalo in", selection: $p.startup) {
                ForEach(LaunchView.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("Hide idle controls in full screen and Visualizer Only", isOn: $p.autoHide)
        }
        Section("Listening view") {
            Toggle("Hide the overlay when playback pauses", isOn: $p.hidePaused)
            hint(
                "The desktop overlay puts lights and lyrics over your other apps. Clicks pass through to the app underneath."
            )
        }
        Section {
            Text(
                "Change lyric, light and 3D styles directly in the player. In desktop mode use the S in the menu bar to return to the listening window."
            )
            .foregroundStyle(.secondary)
            HStack {
                Button("Show player guide") { action(.guide) }
                Button("Run welcome setup again…") { action(.setup) }
            }
        }
    }

    @ViewBuilder private var musicPermission: some View {
        Label("\(p.source.rawValue) controls are disabled", systemImage: "lock.fill")
        hint(
            "Allow \(p.source.appName) under Sorivalo in Privacy & Security → Automation to follow the current track and control playback. Local music and Preview work without it."
        )
        HStack {
            PrivacyButton(audio: false)
            Button("Retry \(p.source.appName) access") { action(.retryMusic) }
        }
    }

    @ViewBuilder private var visuals: some View {
        Section("Listening window and full screen") {
            BackgroundPicker(selection: $p.background)
            PalettePicker(p: p)
            if p.colors == .custom { ColorEditor(p: p) }
            Text(
                "Album cover matches lights to each song. Local music without a cover uses silver on black. Choose a preset or Custom to keep your colors across songs."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Section("Shuffle styles on song change") {
            Toggle("3D visuals", isOn: $p.shuffleOrb)
            Toggle("Lyric animations", isOn: $p.shuffleLyrics)
            Toggle("Edge lights", isOn: $p.shuffleLights)
            hint(
                "Each new song gets a different style for the effects you select. Effects set to Off stay off. Turn off shuffle to return to your own choices."
            )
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

    private func hint(_ explanation: String) -> some View {
        Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var algorithmInfo: String {
        if !p.estimate { return "Keep the whole line visible if individual word times are missing." }
        switch p.algorithm {
        case .adaptive:
            return "Uses syllables, punctuation and the pace of this song. Long notes can still drift."
        case .even: return "Gives every word the same amount of time in each line."
        case .length: return "Gives longer words more time in each line."
        }
    }

    @ViewBuilder private var lyrics: some View {
        Section("Word styles") {
            Toggle("Show full line", isOn: $p.showWordLine)
            hint(
                "Shows the phrase alongside individual words. Songs with only line timing still show the main lyric."
            )
            WordMotionPicker(p: p)
            hint(
                "Choose Words for a fixed position or Drift to move between nearby spots in larger windows. Shuffle varies the transition with each word."
            )
        }
        Section("Synchronization") {
            if let notice = p.notice {
                Text(notice.text)
            } else {
                LabeledContent("Current timing", value: p.timing)
            }
            hint(
                "Some songs mark each word, others only mark the start of each line. Estimates fill in the gaps but can miss long notes. Recorded word times always take priority."
            )
            Toggle("Estimate missing word times", isOn: $p.estimate)
            Picker("Estimation method", selection: $p.algorithm) {
                ForEach(WordAlgorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.disabled(!p.estimate)
            Text(algorithmInfo).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Show the visualizer when timing is missing", isOn: $p.autoVisuals)
            hint(
                "For all music sources, the scene takes center stage until timed lyrics return. If 3D is off, it stays off."
            )
        }
        Section("Local music") {
            hint(
                "Sorivalo checks the song and matching files next to it. For Song.wav, use Song.lrc or Song.ttml. Import to use a different file for this play."
            )
            HStack {
                Button("Import timed lyrics…") { action(.importFile) }
                Button("Reload lyrics") { action(.reload) }
            }.disabled(p.source == .preview || p.transportBlocked)
            hint(
                "LRC is a text file that marks when each line starts. Some also mark words. TTML can include start and end times for each word so the highlight follows held notes."
            )
        }
        Section("Online lyrics") {
            Toggle("Search online for missing local lyrics", isOn: $p.onlineLocal)
            hint(
                "For Apple Music and Spotify, Sorivalo sends the title, artist, album and duration to LRCLIB to look up lyrics. Local files use this service only when enabled and the artist is known."
            )
            Toggle("Try a second source for word timing", isOn: $p.community)
            hint(
                "AMLL is a community collection of timed lyrics. Online searches also send the title and main artist to api.amll.dev. Audio and folder paths stay on your Mac."
            )
        }
    }

    @ViewBuilder private var audio: some View {
        Section("Lighting input") {
            Toggle(
                p.connecting ? "Connecting to system audio…" : "Use system beats",
                isOn: Binding(get: { p.audio }, set: { _ in action(.audio) })
            )
            .disabled(!p.canStartBeats && !p.audio)
            if p.transportBlocked {
                musicPermission
            } else if p.source.isExternal && (p.audioBlocked || p.missingSignal) {
                hint(
                    p.audioBlocked
                        ? "System beats is disabled because macOS denied audio access. Allow Sorivalo in Privacy & Security → Screen & System Audio Recording, then retry. Lyric timing still works."
                        : "No sound detected. A quiet track, protected audio or missing system audio access can cause this. Check Screen & System Audio Recording if music is playing."
                )
                HStack {
                    PrivacyButton(audio: true)
                    if p.audioBlocked { Button("Retry system beats") { action(.retryAudio) } }
                }
            }
            Text(
                p.source == .local
                    ? "Local files drive the visuals directly. System audio capture is off."
                    : p.source.isExternal
                        ? "Analyzes all Mac audio while Sorivalo runs. Audio stays in memory. No microphone is used. This setting is remembered for Apple Music and Spotify. Turn it off to follow lyric timing."
                        : "Choose Apple Music or Spotify in General to use system beats. Preview uses a simulated rhythm."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SensitivityControl(value: $p.sensitivity)
            Text("Higher sensitivity brings out softer drums and hi-hats across lights and 3D visuals.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("How quickly lights fade", selection: $p.decay) {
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
            hint("30 frames per second saves power. 60 makes movement smoother on fast songs.")
            Picker("Render resolution", selection: $p.resolution) {
                ForEach(RenderResolution.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Text(p.resolution.details).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Reduce motion", isOn: $p.reduceMotion)
            Text("Keeps the lights steady and reduces animation. Sorivalo also follows Reduce Motion in macOS.")
                .foregroundStyle(.secondary)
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
