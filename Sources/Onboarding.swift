import SwiftUI

/// Preview choices locally. Only the final action may ask the app delegate to
/// connect to a player, request permissions, or open a library.
struct OnboardingView: View {
    static let size = NSSize(width: 740, height: 486)
    private static let peach = SwiftUI.Color(nsColor: rgb(0xffc4a3))
    private enum Step: Int, CaseIterable { case style, color, source }
    private let p: Preferences
    private let finish: (PlaybackSource, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step
    @State private var lyrics: Typography
    @State private var lights: Lighting
    @State private var orb: Orb
    @State private var choseOrb = false
    @State private var colors: VisualColors
    @State private var source: PlaybackSource?
    @State private var beats = false
    @State private var stage = Stage()

    init(p: Preferences, startAtSource: Bool = false, finish: @escaping (PlaybackSource, Bool) -> Void) {
        self.p = p
        self.finish = finish
        _step = State(initialValue: startAtSource ? .source : .style)
        _lyrics = State(initialValue: p.lyrics)
        _lights = State(initialValue: p.light)
        _orb = State(initialValue: p.orb)
        _colors = State(initialValue: p.colors)
    }

    private var reduced: Bool { reduceMotion || p.reduceMotion }

    var body: some View {
        HStack(spacing: 0) {
            ScenePreview(
                stage: stage, lyrics: lyrics, lights: lights, orb: orb, colors: colors,
                custom: p.customColors.palette, reduced: reduced,
                showWordLine: p.showWordLine, wordMotion: p.wordMotion
            )
            .frame(width: 290).clipped()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    ForEach(Step.allCases, id: \.self) { page in
                        Capsule().fill(page.rawValue <= step.rawValue ? Self.peach : .white.opacity(0.18))
                            .frame(width: 22, height: 4)
                    }
                    Spacer()
                    if step != .source {
                        Button("Skip this step", action: skip).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .frame(height: 22).padding(.bottom, 22)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Step \(step.rawValue + 1) of 3")
                VStack(alignment: .leading, spacing: 0) {
                    switch step {
                    case .style: styleStep
                    case .color: colorStep
                    case .source: sourceStep
                    }
                }.id(step).transition(.opacity)
                Spacer(minLength: 10)
                HStack {
                    if step != .style {
                        Button {
                            step = step == .source ? .color : .style
                        } label: {
                            Label("Back", systemImage: "chevron.left")
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                    Button(action: advance) {
                        Text(actionTitle).font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(minWidth: 76).padding(.horizontal, 18).frame(height: 36)
                            .background(Self.peach, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).keyboardShortcut(.defaultAction)
                    .opacity(step == .source && source == nil ? 0.48 : 1)
                    .disabled(step == .source && source == nil)
                }.frame(height: 40)
            }
            .padding(.horizontal, 34).padding(.top, 24).padding(.bottom, 30)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SwiftUI.Color(nsColor: rgb(0x18161c)))
        .preferredColorScheme(.dark)
        .animation(reduced ? nil : .easeInOut(duration: 0.18), value: step)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.custom("AvenirNext-Bold", size: 27)).accessibilityAddTraits(.isHeader)
            note(detail)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).lineSpacing(2).foregroundStyle(.white.opacity(0.74))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var styleStep: some View {
        heading(
            "Style your player",
            "Try a combination in the silent preview. You can change each effect as you listen.")
        VStack(spacing: 0) {
            stylePicker("Lyrics", "quote.bubble", $lyrics, Typography.allCases)
            Divider()
            stylePicker("Edge lights", "rays", $lights, Lighting.allCases)
            Divider()
            stylePicker(
                "3D visual", "cube",
                Binding(
                    get: { orb },
                    set: { value in
                        orb = value
                        choseOrb = true
                    }), Orb.allCases)
        }.padding(.vertical, 15)
        note("Choose Off to hide an effect. Lyrics follow the timing available for each song.")
    }

    private func stylePicker<T: Hashable & RawRepresentable>(
        _ title: String, _ icon: String, _ value: Binding<T>, _ options: [T]
    ) -> some View where T.RawValue == String {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 23).foregroundStyle(Self.peach)
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer()
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().frame(width: 170).controlSize(.large)
        }.frame(height: 54)
    }

    @ViewBuilder private var colorStep: some View {
        heading(
            "Pick your colors",
            "Match the album cover on each song or keep a favorite palette for your lights and 3D visuals.")
        Grid(horizontalSpacing: 10, verticalSpacing: 12) {
            ForEach([[VisualColors.album, .neon, .sunset], [.ocean, .silver, .custom]], id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { option in
                        let palette = option.palette(for: stage.sleeve.album, custom: p.customColors.palette)
                        choice(option.rawValue, selected: colors == option, action: { colors = option }) {
                            LinearGradient(
                                colors: [palette.hot, palette.middle, palette.cool].map {
                                    SwiftUI.Color(nsColor: $0)
                                },
                                startPoint: .leading, endPoint: .trailing
                            ).frame(height: 18).clipShape(Capsule()).padding(.horizontal, 16)
                        }
                    }
                }
            }
        }.padding(.vertical, 22)
        note("Choose Custom to use your own colors. Edit them in Settings → Visuals.")
    }

    private func choice<Icon: View>(
        _ title: String, selected: Bool, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                icon().frame(height: 21)
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.9)
            }
            .frame(maxWidth: .infinity).frame(height: 74)
            .background(
                selected ? Self.peach.opacity(0.11) : .white.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 11)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 11).stroke(selected ? Self.peach : .clear, lineWidth: 1.5)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var sourceStep: some View {
        Text("Where’s your music?").font(.custom("AvenirNext-Bold", size: 27)).accessibilityAddTraits(.isHeader)
        HStack(spacing: 10) {
            ForEach(PlaybackSource.allCases, id: \.self) { option in
                choice(
                    option == .local ? "Local library" : option.rawValue, selected: source == option,
                    action: {
                        if source != option { beats = option.isExternal && p.rememberSystemBeats }
                        source = option
                    }
                ) {
                    Image(systemName: option.symbol).font(.system(size: 19)).foregroundStyle(Self.peach)
                }
            }
        }.padding(.vertical, 16)
        switch source {
        case .apple, .spotify:
            if let source {
                note(
                    "Allow Automation to read and control playback in the \(source.appName) app on this Mac. Sorivalo sends the title, artist, album and duration to LRCLIB for lyrics."
                )
            }
            Divider().padding(.vertical, 12)
            Toggle("Use system beats (optional)", isOn: $beats)
                .toggleStyle(.switch).controlSize(.small).font(.system(size: 14, weight: .medium))
            note(
                "Follow beats from all Mac audio. Sorivalo remembers this choice and stops listening when you quit. Audio stays on your Mac. No microphone is used."
            )
            .padding(.top, 6)
        case .local:
            note(
                "Choose folders in your library. Sorivalo plays the files and reads their beats directly. No Automation or system audio permission is needed."
            )
            note("Your audio stays on your Mac. You can turn on online lyric searches in Settings → Lyrics.")
                .padding(.top, 14)
        case .preview:
            note(
                "Try the sample lyrics and simulated beats in silence. Preview needs no permissions and works offline."
            )
        case nil:
            note(
                "Select a source to see how it works and what access it needs. You can switch sources from the player at any time."
            )
        }
    }

    private var actionTitle: String {
        guard step == .source else { return "Continue" }
        switch source {
        case .apple: return "Connect Apple Music"
        case .spotify: return "Connect Spotify"
        case .local: return "Open library"
        case .preview: return "Start silent preview"
        case nil: return "Choose a source"
        }
    }

    private func skip() {
        if step == .style {
            lyrics = p.lyrics
            orb = p.orb
            choseOrb = false
            lights = p.light
        } else {
            colors = p.colors
        }
        advance()
    }

    private func advance() {
        switch step {
        case .style: step = .color
        case .color: step = .source
        case .source:
            guard let source else { return }
            if p.lyrics != lyrics { p.chooseLyrics(lyrics) }
            if p.light != lights { p.light = lights }
            if choseOrb { p.chooseOrb(orb) }
            if p.colors != colors { p.colors = colors }
            finish(source, source.isExternal && beats)
        }
    }
}

/// The walkthrough has its own silent clock and sample sleeve. It uses the
/// player's drawing routines without initializing any audio or Music clients.
private struct ScenePreview: View {
    let stage: Stage
    let lyrics: Typography
    let lights: Lighting
    let orb: Orb
    let colors: VisualColors
    let custom: Palette
    let reduced: Bool
    let showWordLine: Bool
    let wordMotion: WordMotion
    @State private var start = Date()
    @State private var history = PreviewHistory()

    private final class PreviewHistory {
        var coastline = Coastline()

        init() {
            for j in (1...16).reversed() {
                let time = -Double(j) * 0.5
                var frame = Frame()
                frame.position = time
                frame.updateBands(nil)
                coastline.record(time: time, bands: frame.bands, pulse: frame.pulse)
            }
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.black.opacity(0.35), .clear, .black.opacity(0.4), .black.opacity(0.52)],
                startPoint: .top, endPoint: .bottom)
            TimelineView(.animation(minimumInterval: 1 / 24, paused: reduced)) { context in
                let time = reduced ? 2.9 : max(0, context.date.timeIntervalSince(start)) + 2.9
                SwiftUI.Canvas { graphics, size in
                    graphics.withCGContext { c in
                        c.translateBy(x: 0, y: size.height)
                        c.scaleBy(x: 1, y: -1)
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                        draw(c, in: CGRect(origin: .zero, size: size), time: time)
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
            }
            VStack {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(decorative: GrooveMark.image, scale: 3)
                        Text("Sorivalo").font(.custom("AvenirNext-Bold", size: 25))
                    }
                    Text("By Rishit Chugh").font(.system(size: 12, weight: .medium))
                }
                Spacer()
                Label("Silent preview", systemImage: "speaker.slash.fill")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            }.padding(.vertical, 48)
        }
        .background {
            Image(decorative: stage.sleeve.cover, scale: 1).resizable().scaledToFill()
        }
        .accessibilityHidden(true)
    }

    private func draw(_ c: CGContext, in bounds: CGRect, time: Double) {
        var frame = Frame()
        frame.lyrics = lyrics
        frame.showWordLine = showWordLine
        frame.wordMotion = wordMotion
        frame.light = lights
        frame.orb = orb
        frame.reduced = reduced
        frame.position = time.truncatingRemainder(dividingBy: 20)
        frame.pulse = exp(-5 * time.truncatingRemainder(dividingBy: 0.55))
        frame.updateBands(nil)
        if stage.sleeve.scheme != colors { stage.sleeve.scheme = colors }
        if stage.sleeve.custom.id != custom.id { stage.sleeve.custom = custom }
        if lights == .coastline && !reduced {
            history.coastline.record(time: time - 2.9, bands: frame.bands, pulse: frame.pulse)
            frame.coastline = history.coastline
            frame.position = time - 2.9
        }
        stage.lighting(c, bounds, frame, overlay: false, controls: false)
        frame.position = time.truncatingRemainder(dividingBy: 20)
        if orb != .off {
            let center = lyrics == .off ? bounds.midY : bounds.height * 0.61
            let rect = CGRect(x: bounds.midX - 108, y: center - 108, width: 216, height: 216)
            OrbView.drawFallback(c, in: rect, frame: frame, sleeve: stage.sleeve)
        }
        let area = CGRect(x: 20, y: 84, width: bounds.width - 40, height: 160)
        stage.lyrics(c, frame, area, scale: 0.46, overlay: false)
    }
}
