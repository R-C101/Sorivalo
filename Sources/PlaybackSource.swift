enum PlaybackSource: String, CaseIterable, Sendable {
    case apple = "Apple Music"
    case spotify = "Spotify"
    case local = "Local files"
    case preview = "Preview"

    var symbol: String {
        switch self {
        case .apple: return "music.note"
        case .spotify: return "waveform.circle"
        case .local: return "folder"
        case .preview: return "play.rectangle"
        }
    }

    var isExternal: Bool { bundleID != nil }
    var appName: String { self == .apple ? "Music" : rawValue }
    var bundleID: String? {
        switch self {
        case .apple: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        case .local, .preview: return nil
        }
    }
}
