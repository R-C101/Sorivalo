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

    var visibleOrb: Orb { visualizerOnly && orb == .off ? .ferro : orb }
    var visibleLyrics: Typography { visualizerOnly ? .off : lyrics }

    func chooseOrb(_ value: Orb) {
        if value == .off { visualizerOnly = false }
        orb = value
    }

    func chooseLyrics(_ value: Typography) {
        if value != .off { visualizerOnly = false }
        lyrics = value
    }

    @Published var startup: LaunchView { didSet { save(startup.rawValue, "startup") } }
    @Published var autoHide: Bool { didSet { save(autoHide, "autoHide") } }
    @Published var hidePaused: Bool { didSet { save(hidePaused, "hidePaused") } }
    @Published var algorithm: WordAlgorithm { didSet { save(algorithm.rawValue, "wordAlgorithm") } }
    @Published var decay: PulseDecay { didSet { save(decay.rawValue, "pulseDecay") } }
    @Published var delay: Double { didSet { save(delay, "delay") } }
    @Published var orb: Orb { didSet { save(orb.rawValue, "orb") } }
    @Published var transcript = ""
    @Published var lyrics: Typography { didSet { save(lyrics.rawValue, "lyrics") } }
    @Published var light: Lighting { didSet { save(light.rawValue, "light") } }
    @Published var colors: VisualColors { didSet { save(colors.rawValue, "colors") } }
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
            "lightweight": true,
        ])
        background = Backdrop(rawValue: defaults.string(forKey: "background") ?? "") ?? .artwork
        visualizerOnly = defaults.bool(forKey: "visualizerOnly")
        startup = LaunchView(rawValue: defaults.string(forKey: "startup") ?? "") ?? .window
        autoHide = defaults.bool(forKey: "autoHide")
        hidePaused = defaults.bool(forKey: "hidePaused")
        algorithm = WordAlgorithm(rawValue: defaults.string(forKey: "wordAlgorithm") ?? "") ?? .adaptive
        decay = PulseDecay(rawValue: defaults.string(forKey: "pulseDecay") ?? "") ?? .natural
        delay = min(0.8, max(0, defaults.double(forKey: "delay")))
        orb = Orb(rawValue: defaults.string(forKey: "orb") ?? "") ?? .off
        lyrics = Typography(rawValue: defaults.string(forKey: "lyrics") ?? "") ?? .words
        light = Lighting(rawValue: defaults.string(forKey: "light") ?? "") ?? .pulse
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
