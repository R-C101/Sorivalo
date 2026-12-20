/// Background playback conditions belong in the controls. The stage only
/// renders the song, so a provider or player error can never become a lyric.
enum PlaybackNotice: Hashable {
    case connecting(PlaybackSource)
    case play(PlaybackSource)
    case install(PlaybackSource)
    case check(PlaybackSource)
    case permission(PlaybackSource)
    case library, intermission, looking, plain, missing, offline

    var text: String {
        switch self {
        case .connecting(let player): return "Connecting to \(player.rawValue)…"
        case .play(let player): return "Play a song in \(player.rawValue)."
        case .install(let player): return "Install the \(player.appName) app or choose another music source."
        case .check(let player): return "Check that \(player.rawValue) is open and playing."
        case .permission(let player): return "Check \(player.appName) access in Settings → General."
        case .library: return "Choose a song in your music library (⌘4)."
        case .intermission: return "Waiting for the next song in Spotify."
        case .looking: return "Checking for timed lyrics…"
        case .plain: return "These lyrics have no timing. Press ⌘T to read them."
        case .missing: return "This song has no timed lyrics."
        case .offline: return "Couldn’t reach the lyrics service. Press ⌘R to retry."
        }
    }

    var showsBriefly: Bool {
        switch self {
        case .connecting, .looking, .intermission: return false
        default: return true
        }
    }

    static func playerIssue(_ error: Error, source: PlaybackSource) -> Self {
        switch error {
        case Music.Failure.permission: return .permission(source)
        case Music.Failure.notInstalled: return .install(source)
        case Music.Failure.idle: return .play(source)
        case Music.Failure.intermission: return .intermission
        default: return .check(source)
        }
    }
}
