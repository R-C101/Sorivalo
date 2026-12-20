import Combine
import Foundation

enum LaunchView: String, CaseIterable {
    case window = "Listening window"
    case fullScreen = "Full screen"
    case overlay = "Desktop overlay"
}

enum PulseDecay: String, CaseIterable {
    case quick = "Quick"
    case natural = "Natural"
    case lingering = "Lingering"
    var rate: Double {
        switch self {
        case .quick: return 14
        case .natural: return 7.6
        case .lingering: return 4
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    var changed: (() -> Void)?

    @Published var background: Backdrop { didSet { save(background.rawValue, "background") } }
    @Published var visualizerOnly: Bool { didSet { save(visualizerOnly, "visualizerOnly") } }

    @Published var songStyles = SongStyles()
    @Published var shuffleLyrics: Bool {
        didSet {
            if !shuffleLyrics { songStyles.lyrics = nil }
            save(shuffleLyrics, "shuffleLyrics")
        }
    }
    @Published var shuffleOrb: Bool {
        didSet {
            if !shuffleOrb { songStyles.orb = nil }
            save(shuffleOrb, "shuffleOrb")
        }
    }
    @Published var shuffleLights: Bool {
        didSet {
            if !shuffleLights { songStyles.light = nil }
            save(shuffleLights, "shuffleLights")
        }
    }
    @Published var autoVisuals: Bool { didSet { save(autoVisuals, "autoVisuals") } }
    @Published var missingLocalTiming = false

    var automaticStage: Bool { source == .local && missingLocalTiming && autoVisuals }
    var visibleOrb: Orb {
        if orb != .off { return songStyles.orb ?? orb }
        if visualizerOnly {
            return songStyles.orb ?? .ferro
        }
        return .off
    }
    var visibleLyrics: Typography { visualizerOnly ? .off : (songStyles.lyrics ?? lyrics) }
    var visibleLight: Lighting { songStyles.light ?? light }

    func chooseOrb(_ value: Orb) {
        if value == .off { visualizerOnly = false }
        orb = value
    }

    func chooseLyrics(_ value: Typography) {
        if value != .off { visualizerOnly = false }
        lyrics = value
    }

    @Published var launchStyle: LaunchStyle {
        didSet { defaults.set(launchStyle.rawValue, forKey: "launchStyle") }
    }
    @Published var startup: LaunchView { didSet { save(startup.rawValue, "startup") } }
    @Published var autoHide: Bool { didSet { save(autoHide, "autoHide") } }
    @Published var hidePaused: Bool { didSet { save(hidePaused, "hidePaused") } }
    @Published var algorithm: WordAlgorithm { didSet { save(algorithm.rawValue, "wordAlgorithm") } }
    @Published var decay: PulseDecay { didSet { save(decay.rawValue, "pulseDecay") } }
    @Published var delay: Double { didSet { save(delay, "delay") } }
    @Published var orb: Orb {
        didSet {
            songStyles.orb = nil
            save(orb.rawValue, "orb")
        }
    }
    @Published var transcript = ""
    @Published var showWordLine: Bool { didSet { save(showWordLine, "showWordLine") } }
    @Published var wordMotion: WordMotion { didSet { save(wordMotion.rawValue, "wordMotion") } }
    @Published var lyrics: Typography {
        didSet {
            songStyles.lyrics = nil
            save(lyrics.rawValue, "lyrics")
        }
    }
    @Published var light: Lighting {
        didSet {
            songStyles.light = nil
            save(light.rawValue, "light")
        }
    }
    @Published var colors: VisualColors { didSet { save(colors.rawValue, "colors") } }
    @Published var customColors: CustomColors { didSet { save(customColors.values, "customColors") } }
    @Published var albumPalette = Palette.silver
    @Published var sensitivity: Double { didSet { save(sensitivity, "sensitivity") } }
    @Published var brightness: Double { didSet { save(brightness, "brightness") } }
    @Published var estimate: Bool { didSet { save(estimate, "estimate") } }
    @Published var artwork: Bool { didSet { save(artwork, "artwork") } }
    @Published var community: Bool { didSet { save(community, "community") } }
    let queue = LocalQueue()
    @Published var source: PlaybackSource { didSet { save(source.rawValue, "source") } }
    @Published var onlineLocal: Bool { didSet { save(onlineLocal, "onlineLocal") } }
    @Published var reduceMotion: Bool { didSet { save(reduceMotion, "reduceMotion") } }
    @Published var offset: Double = 0
    var setupComplete: Bool {
        get { defaults.bool(forKey: "setupComplete") }
        set { defaults.set(newValue, forKey: "setupComplete") }
    }

    // Only the listener's choice survives quit. A fresh tap must still
    // succeed before the UI indicates that system audio is active.
    var rememberSystemBeats: Bool {
        get { defaults.bool(forKey: "rememberSystemBeats") }
        set { defaults.set(newValue, forKey: "rememberSystemBeats") }
    }

    // Remember refusals so reopening the app does not retry them. A saved
    // preference never grants access. macOS authorizes every connection.
    @Published private var blockedPlayers = Set<PlaybackSource>()
    func setBlocked(_ blocked: Bool, for source: PlaybackSource) {
        guard source.isExternal, blocked != blockedPlayers.contains(source) else { return }
        if blocked { blockedPlayers.insert(source) } else { blockedPlayers.remove(source) }
        defaults.set(blockedPlayers.compactMap(\.bundleID).sorted(), forKey: "blockedPlayers")
    }

    @Published var audioBlocked: Bool {
        didSet { defaults.set(audioBlocked, forKey: "audioBlocked") }
    }
    @Published var missingSignal = false
    var transportBlocked: Bool { blockedPlayers.contains(source) }
    var canStartBeats: Bool { source.isExternal && !connecting && !transportBlocked && !audioBlocked }
    @Published var audio = false
    @Published var connecting = false
    @Published var resolution: RenderResolution { didSet { save(resolution.rawValue, "resolution") } }
    @Published var lightweight: Bool { didSet { save(lightweight, "lightweight") } }
    @Published var timing = ""
    @Published var playing = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "sensitivity": Reactivity.defaultSensitivity, "autoHide": true, "brightness": 1.0, "artwork": true,
            "lightweight": true, "autoVisuals": true, "showWordLine": true,
        ])
        let denied = Set(defaults.stringArray(forKey: "blockedPlayers") ?? [])
        blockedPlayers = Set(PlaybackSource.allCases.filter { player in
            guard let id = player.bundleID else { return false }
            return denied.contains(id)
        })
        audioBlocked = defaults.bool(forKey: "audioBlocked")
        shuffleLyrics = defaults.bool(forKey: "shuffleLyrics")
        shuffleOrb = defaults.bool(forKey: "shuffleOrb")
        shuffleLights = defaults.bool(forKey: "shuffleLights")
        autoVisuals = defaults.bool(forKey: "autoVisuals")
        background = Backdrop(rawValue: defaults.string(forKey: "background") ?? "") ?? .artwork
        visualizerOnly = defaults.bool(forKey: "visualizerOnly")
        launchStyle = LaunchStyle(rawValue: defaults.string(forKey: "launchStyle") ?? "") ?? .sound
        startup = LaunchView(rawValue: defaults.string(forKey: "startup") ?? "") ?? .window
        autoHide = defaults.bool(forKey: "autoHide")
        hidePaused = defaults.bool(forKey: "hidePaused")
        algorithm = WordAlgorithm(rawValue: defaults.string(forKey: "wordAlgorithm") ?? "") ?? .adaptive
        decay = PulseDecay(rawValue: defaults.string(forKey: "pulseDecay") ?? "") ?? .natural
        delay = min(0.8, max(0, defaults.double(forKey: "delay")))
        orb = Orb(rawValue: defaults.string(forKey: "orb") ?? "") ?? .ferro
        showWordLine = defaults.bool(forKey: "showWordLine")
        wordMotion = WordMotion(rawValue: defaults.string(forKey: "wordMotion") ?? "") ?? .shuffle
        lyrics = Typography(rawValue: defaults.string(forKey: "lyrics") ?? "") ?? .words
        light = Lighting(rawValue: defaults.string(forKey: "light") ?? "") ?? .coastline
        customColors = CustomColors(defaults.array(forKey: "customColors") as? [Int])
        colors = VisualColors(rawValue: defaults.string(forKey: "colors") ?? "") ?? .album
        sensitivity = min(1, max(0, defaults.double(forKey: "sensitivity")))
        brightness = max(0.05, min(1, defaults.double(forKey: "brightness")))
        estimate = defaults.bool(forKey: "estimate")
        artwork = defaults.bool(forKey: "artwork")
        source =
            PlaybackSource(rawValue: defaults.string(forKey: "source") ?? "")
            ?? (defaults.bool(forKey: "followMusic") ? .apple : .preview)
        onlineLocal = defaults.bool(forKey: "onlineLocal")
        community = defaults.bool(forKey: "community")
        resolution = RenderResolution(rawValue: defaults.string(forKey: "resolution") ?? "") ?? .high
        lightweight = defaults.bool(forKey: "lightweight")
        reduceMotion = defaults.bool(forKey: "reduceMotion")
    }
    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        changed?()
    }
    func shift(_ change: Double) { offset = max(-5, min(5, (offset * 10 + change * 10).rounded() / 10)) }
}
