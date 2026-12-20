import SwiftUI

/// All controls and menu shortcuts mutate the same session and preferences.
enum Command {
    case settings, support, overlay, fullscreen, fullVisualizer, importFile, reload, audio, transcript
    case transport(Int)
    case setup, guide, finishGuide, retryAudio, retryMusic
    case visualSettings, library, addFolders, openAudio
    case file(Int)
    case seek(Double)
}

struct BackgroundPicker: View {
    @Binding var selection: Backdrop
    var body: some View {
        Picker("Background", selection: $selection) {
            ForEach(Backdrop.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }
}

struct PalettePicker: View {
    @ObservedObject var p: Preferences

    var body: some View {
        let palette = p.colors.palette(for: p.albumPalette, custom: p.customColors.palette)
        HStack(spacing: 12) {
            Picker("Visual colors", selection: $p.colors) {
                ForEach(VisualColors.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            LinearGradient(
                colors: [palette.hot, palette.middle, palette.cool].map { SwiftUI.Color(nsColor: $0) },
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: 72, height: 12).clipShape(Capsule()).accessibilityHidden(true)
        }.help("Album cover samples colors from each song for the edge lights and 3D visuals.")
    }
}

struct SensitivityControl: View {
    @Binding var value: Double

    var body: some View {
        HStack {
            Text("Sensitivity")
            Slider(value: $value, in: 0...1, step: 0.01)
                .accessibilityLabel("Sensitivity")
                .accessibilityValue(Text(value, format: .percent))
            Text(value, format: .percent).monospacedDigit().frame(width: 46)
            Button {
                value = Reactivity.defaultSensitivity
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset sensitivity")
            .help("Reset sensitivity to 70%")
        }.help("Higher values pick up quieter hits and increase movement in lights and 3D visuals.")
    }
}

struct ControlBar: View {
    @ObservedObject var p: Preferences
    var guide: GuideStep? = nil
    var onPanelChange: ((Bool) -> Void)? = nil
    let action: (Command) -> Void
    @State private var opened: Page?
    enum Page: String, Identifiable, CaseIterable {
        case type = "Lyrics"
        case border = "Lights"
        case orb = "3D"
        case sync = "Timing"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 5) {
            if guide == nil, let notice = p.notice, notice.showsBriefly, !p.visualizerOnly,
                p.visibleLyrics != .off || p.transportBlocked || !p.playing
            {
                PlaybackHint(notice: notice, reduced: p.reduceMotion)
                    .id(notice)
            }
            if p.source == .local { FileScrubber(queue: p.queue, action: action).disabled(guide != nil) }
            HStack(spacing: 16) {
                HStack(spacing: 16) {
                    Menu {
                        ForEach(PlaybackSource.allCases.filter(\.isExternal), id: \.self) { source in
                            Button(source.rawValue) { p.source = source }
                        }
                        Button("Music library…") { action(.library) }
                        Button("Add music folder…") { action(.addFolders) }
                        Button("Open audio files…") { action(.openAudio) }
                        if p.source != .local && p.queue.current != nil {
                            Button("Return to local queue") { p.source = .local }
                        }
                        Button("Silent preview") { p.source = .preview }
                    } label: {
                        Label(p.source.rawValue, systemImage: p.source.symbol)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    Divider().frame(height: 19)
                    HStack(spacing: 13) {
                        icon(
                            "backward.fill", p.source != .preview ? "Previous track" : "Back 3 seconds",
                            .transport(-1))
                        icon(
                            p.playing ? "pause.fill" : "play.fill", p.playing ? "Pause" : "Play", .transport(0),
                            size: 19)
                        icon(
                            "forward.fill", p.source != .preview ? "Next track" : "Forward 3 seconds",
                            .transport(1)
                        )
                    }.disabled(p.transportBlocked)
                }.guideTarget(.source, current: guide)
                Divider().frame(height: 19)
                HStack(spacing: 4) {
                    option(.type, "textformat")
                    option(.border, "rays")
                    option(.orb, "cube")
                    option(.sync, "timer")
                }
                if !p.transcript.isEmpty {
                    icon("text.alignleft", "Read transcript", .transcript).disabled(guide != nil)
                }
                Divider().frame(height: 19)
                HStack(spacing: 16) {
                    if p.source == .local {
                        icon("music.note.house", "Music library", .library)
                        QueueMenu(queue: p.queue, action: action)
                    } else {
                        Button {
                            action(.audio)
                        } label: {
                            Image(systemName: "waveform").font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(p.audio ? SwiftUI.Color.green : SwiftUI.Color.primary)
                                .frame(width: 24, height: 30)
                        }
                        .disabled(!p.canStartBeats && !p.audio).help(
                            p.audioBlocked || p.transportBlocked
                                ? "Check permissions in Settings → Audio"
                                : "Analyze system audio for beat lighting"
                        )
                        .accessibilityLabel(p.audio ? "Disable system beats" : "Enable system beats")
                    }
                }.guideTarget(.input, current: guide)
                HStack(spacing: 16) {
                    icon("gearshape", "Settings…", .settings)
                    icon("macwindow.on.rectangle", "Desktop overlay", .overlay)
                    icon("arrow.up.left.and.arrow.down.right", "Full screen", .fullscreen)
                }.guideTarget(.views, current: guide)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 20).frame(height: 48)
            .background(.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onChange(of: opened) { _, page in onPanelChange?(page != nil) }
        .popover(item: $opened, arrowEdge: .top) { initialPage in
            Studio(p: p, selected: initialPage) { command in
                opened = nil
                action(command)
            }
            .preferredColorScheme(.dark)
        }
    }

    private func icon(_ image: String, _ title: String, _ command: Command, size: CGFloat = 15) -> some View {
        Button {
            action(command)
        } label: {
            Image(systemName: image).font(.system(size: size, weight: .semibold))
                .frame(width: 23, height: 30).contentShape(Rectangle())
        }.accessibilityLabel(title).help(title)
    }

    private func option(_ page: Page, _ symbol: String) -> some View {
        Button {
            opened = page
        } label: {
            Label(page.rawValue, systemImage: symbol)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 7).frame(height: 32)
                .background(.white.opacity(opened == page ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.guideTarget(GuideStep(page: page), current: guide)
    }
}

/// One short explanation per change, even when a player is polled repeatedly.
/// The same explanation stays available in Timing after the controls fade.
private struct PlaybackHint: View {
    let notice: PlaybackNotice
    let reduced: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    var body: some View {
        VStack(spacing: 0) {
            if visible {
                Text(notice.text)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(.black.opacity(0.66), in: Capsule())
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 0)
        .allowsHitTesting(false)
        .task {
            let animation: Animation? = reduced || reduceMotion ? nil : .easeOut(duration: 0.2)
            do {
                try await Task.sleep(for: .milliseconds(320))
                withAnimation(animation) { visible = true }
                try await Task.sleep(for: .seconds(4))
                withAnimation(animation) { visible = false }
            } catch { return }
        }
    }
}

private struct Studio: View {
    @ObservedObject var p: Preferences
    @State var selected: ControlBar.Page
    let action: (Command) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Picker("Customize", selection: $selected) {
                ForEach(ControlBar.Page.allCases) { page in Text(page.rawValue).tag(page) }
            }.pickerStyle(.segmented).labelsHidden()
            switch selected {
            case .type:
                gallery(
                    Typography.allCases, selection: Binding(get: { p.visibleLyrics }, set: p.chooseLyrics),
                    symbols: [
                        "textformat.size.larger", "point.topleft.down.to.point.bottomright.curvepath",
                        "text.alignleft", "bubble.left.and.bubble.right.fill",
                        "mic.fill",
                        "square.stack.3d.up.fill", "keyboard", "square.3.layers.3d", "sparkles",
                        "text.line.first.and.arrowtriangle.forward", "seal.fill", "rainbow", "scope",
                        "rectangle.split.2x1", "opticaldisc", "pianokeys", "map.fill",
                        "eye.slash",
                    ])

                if p.visibleLyrics.hasWordLine {
                    HStack {
                        Toggle("Show full line", isOn: $p.showWordLine).toggleStyle(.switch)
                        Spacer()
                        if p.visibleLyrics.usesWordMotion {
                            WordMotionPicker(p: p).fixedSize()
                        }
                    }
                }
            case .border:
                gallery(
                    Lighting.allCases, selection: Binding(get: { p.visibleLight }, set: { p.light = $0 }),
                    symbols: [
                        "waveform.path.ecg", "chart.bar.fill", "equal.rectangle", "water.waves",
                        "circle.dashed",
                        "viewfinder", "gauge.with.dots.needle.67percent", "sparkles", "diamond", "mountain.2",
                        "sun.max",
                        "eye.slash",
                    ])
                HStack {
                    Text("Brightness")
                    Slider(value: $p.brightness, in: 0.05...1)
                    Text(p.brightness, format: .percent).monospacedDigit().frame(width: 46)
                }
                BackgroundPicker(selection: $p.background)
                PalettePicker(p: p)
                if p.colors == .custom { Button("Edit colors in Visuals…") { action(.visualSettings) } }
                SensitivityControl(value: $p.sensitivity)
                Text(
                    p.source == .local
                        ? "Following local audio"
                        : p.audio
                            ? "Using system audio"
                            : p.source.isExternal ? "Following lyric cues" : "Simulated beats"
                )
                .foregroundStyle(.secondary)
            case .orb:
                gallery(
                    Orb.allCases, selection: Binding(get: { p.visibleOrb }, set: p.chooseOrb),
                    symbols: [
                        "circle.slash", "aqi.medium", "globe", "bolt.fill", "drop.fill", "infinity", "cylinder",
                        "bolt.horizontal.circle",
                    ])
                BackgroundPicker(selection: $p.background)
                PalettePicker(p: p)
                if p.colors == .custom { Button("Edit colors in Visuals…") { action(.visualSettings) } }
                SensitivityControl(value: $p.sensitivity)
                Divider()
                HStack {
                    Toggle("Visualizer only", isOn: $p.visualizerOnly).toggleStyle(.switch)
                    Spacer()
                    Button("Full screen visualizer") { action(.fullVisualizer) }
                }
                if !p.visualizerOnly {
                    Toggle(
                        "Center the visual and hide album details",
                        isOn: Binding(get: { !p.artwork }, set: { p.artwork = !$0 }))
                } else {
                    Text("Press ⌘3 to return to your listening layout.").font(.callout).foregroundStyle(
                        .secondary)
                }
            case .sync:
                Text(p.notice?.text ?? p.timing).font(.headline)
                Text(
                    "Word timing follows recorded cues. Line timing keeps the whole phrase visible. Estimates can drift on long notes."
                ).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Later") { p.shift(-0.1) }
                    Slider(value: $p.offset, in: -5...5, step: 0.1)
                    Button("Earlier") { p.shift(0.1) }
                    Text(String(format: "%+.1f s", p.offset)).monospacedDigit().frame(width: 52)
                    Button("Reset") { p.offset = 0 }
                }.disabled(p.notice != nil)
                Divider()
                Button("Open Settings…") { action(.settings) }
                HStack {
                    Button("Import timed lyrics…") { action(.importFile) }
                    Button("Reload lyrics") { action(.reload) }
                    if !p.transcript.isEmpty { Button("Transcript") { action(.transcript) } }
                }.disabled(p.source == .preview || p.transportBlocked)
            }
        }.frame(width: 430, alignment: .leading).padding(18)
    }

    private func gallery<T: RawRepresentable & Hashable>(_ items: [T], selection: Binding<T>, symbols: [String])
        -> some View where T.RawValue == String
    {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
            ForEach(0..<items.count, id: \.self) { i in
                let choice = items[i]
                let checked = selection.wrappedValue == choice
                Button {
                    selection.wrappedValue = choice
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: symbols[i]).font(.system(size: 18, weight: .medium)).frame(height: 21)
                        Text(choice.rawValue).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .foregroundStyle(checked ? SwiftUI.Color.black : SwiftUI.Color.white)
                    .background(
                        checked ? SwiftUI.Color.white : SwiftUI.Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        }
    }
}
