import AppKit
import OSAKit
import QuartzCore

struct Track: Equatable, Sendable {
    let name: String
    let artist: String
    let album: String
    let duration: Double
    static let sample = Track(name: "Afterglow", artist: "Low Orbit", album: "Horizon", duration: 20)
}

protocol ExternalPlayer: Sendable {
    func automationAllowed(for source: PlaybackSource) async -> Bool
    func checkAutomation(for source: PlaybackSource) async throws
    func read(for source: PlaybackSource) async throws -> Music.Snapshot
    func perform(_ action: Music.Action, for source: PlaybackSource) async throws
    func artworkData(for source: PlaybackSource) async -> Data?
}

/// A player can wait on Apple Events or an Automation prompt for several seconds.
/// A dedicated serial executor keeps that work off AppKit's main thread and
/// prevents two operations from using the same AppleScript instance at once.
actor Music: ExternalPlayer {
    struct Snapshot: Sendable {
        let track: Track
        let position: Double
        let playing: Bool
        let sampledAt: CFTimeInterval
    }

    enum Failure: Error {
        case idle, intermission
        case notInstalled
        case permission
        case unavailable(Int, String)
    }

    enum Action: String, CaseIterable, Sendable {
        case previous = "previous track"
        case playPause = "playpause"
        case next = "next track"

        var source: String { Script.transport(self).source(for: .apple) }
    }

    private let queue = DispatchSerialQueue(label: "Rimlight.Music", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let language: OSALanguageInstance?
    private var scripts: [String: OSAScript] = [:]

    init() {
        // Only compile the selected player's scripts after the user chooses it.
        if let appleScript = OSALanguage(forName: "AppleScript"), appleScript.isThreadSafe {
            language = OSALanguageInstance(language: appleScript)
        } else {
            language = nil
        }
    }

    // A player previously denied permission may have been enabled in
    // System Settings. Never launch it or show a dialog just to find out.
    func automationAllowed(for source: PlaybackSource) -> Bool {
        guard !Task.isCancelled, let id = source.bundleID,
            !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        else { return false }
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        return AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), false) == noErr
    }

    func checkAutomation(for source: PlaybackSource) throws {
        _ = try execute(.access, for: source)
    }

    func read(for source: PlaybackSource) throws -> Snapshot {
        let result = try execute(.query, for: source)
        return try Self.snapshot(from: result, at: CACurrentMediaTime(), source: source)
    }

    func perform(_ action: Action, for source: PlaybackSource) throws {
        _ = try execute(.transport(action), for: source)
    }

    func artworkData(for source: PlaybackSource) async -> Data? {
        guard let result = try? execute(.cover, for: source) else { return nil }
        if source == .apple { return result.data }
        guard let value = result.stringValue, let url = URL(string: value) else { return nil }
        // Awaiting the CDN leaves the actor free to poll and handle transport.
        let request = URLRequest(url: url, timeoutInterval: 5)
        guard
            let response = try? await BoundedDownload.fetch(
                request, maxBytes: 32_000_000, allows: { SpotifyCover.allows($0) }),
            response.status == 200
        else { return nil }
        return response.data
    }

    private func execute(_ command: Script, for player: PlaybackSource) throws -> NSAppleEventDescriptor {
        try Task.checkCancellation()
        guard let id = player.bundleID else { throw Failure.idle }
        // Resolving an absent dictionary can open an app chooser. Never compile
        // or send events to a player that's missing or has been closed.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) == nil {
                throw Failure.notInstalled
            }
            throw Failure.idle
        }
        guard let language else {
            throw Failure.unavailable(-1, "AppleScript is unavailable")
        }

        let source = command.source(for: player)
        let script =
            scripts[source] ?? OSAScript(source: source, from: nil, languageInstance: language, using: [])
        var error: NSDictionary?
        guard let result = script.executeAndReturnError(&error) else {
            let code = error?[OSAScriptErrorNumber] as? Int ?? 0
            if code == -1743 { throw Failure.permission }
            if code == -1728 || code == -600 { throw Failure.idle }
            let message =
                error?[OSAScriptErrorBriefMessage] as? String
                ?? error?[OSAScriptErrorMessage] as? String
                ?? "\(player.appName) did not respond"
            throw Failure.unavailable(code, message)
        }
        scripts[source] = script
        return result
    }

    static func snapshot(
        from reply: NSAppleEventDescriptor, at sampledAt: CFTimeInterval, source: PlaybackSource = .apple
    ) throws -> Snapshot {
        if source == .spotify, reply.numberOfItems == 1, reply.atIndex(1)?.stringValue == "spotify:ad" {
            throw Failure.intermission
        }
        guard reply.numberOfItems == 6,
            let title = reply.atIndex(1)?.stringValue, !title.isEmpty
        else { throw Failure.idle }
        // Spotify returns duration in milliseconds despite its dictionary's
        // description. Its player position and both Music fields use seconds.
        let duration = (reply.atIndex(4)?.doubleValue ?? 0) / (source == .spotify ? 1000 : 1)
        let position = reply.atIndex(5)?.doubleValue ?? 0
        let track = Track(
            name: title,
            artist: reply.atIndex(2)?.stringValue ?? "",
            album: reply.atIndex(3)?.stringValue ?? "",
            duration: duration.isFinite ? max(0, duration) : 0)
        return Snapshot(
            track: track,
            position: position.isFinite ? max(0, position) : 0,
            playing: reply.atIndex(6)?.booleanValue ?? false,
            sampledAt: sampledAt)
    }

    private enum Script {
        case query, cover, access
        case transport(Action)

        func source(for player: PlaybackSource) -> String {
            guard let id = player.bundleID else { return "" }
            let timeout: Int
            let body: String
            switch self {
            case .access:
                timeout = 5
                body = "return player state"
            case .transport(let action):
                timeout = 2
                body = action.rawValue + "\nreturn true"
            case .cover:
                timeout = 2
                body =
                    player == .spotify
                    ? "return artwork url of current track"
                    : "return raw data of artwork 1 of current track"
            case .query:
                timeout = 3
                // The two dictionaries share these property names. A cloud
                // track may lack an ID, album or artist while it loads.
                let checkAd =
                    player == .spotify
                    ? """
                    try
                        if (id of current track as text) starts with "spotify:ad:" then return {"spotify:ad"}
                    end try
                    """ : ""
                body = """
                    set playbackState to get player state
                    if playbackState is stopped then return {}
                    \(checkAd)
                    set songTitle to get name of current track
                    if songTitle is missing value then return {}
                    set songArtist to ""
                    set albumTitle to ""
                    set songLength to 0
                    try
                        set songArtist to get artist of current track
                    end try
                    try
                        set albumTitle to get album of current track
                    end try
                    try
                        set songLength to get duration of current track
                    end try
                    set playhead to get player position
                    return {songTitle, songArtist, albumTitle, songLength, playhead, (playbackState is playing)}
                    """
            }
            return """
                tell application id "\(id)"
                    with timeout of \(timeout) seconds
                        \(body)
                    end timeout
                end tell
                """
        }
    }

    // Compile-only diagnostics are never shared with the background executor.
    static var query: NSAppleScript? { NSAppleScript(source: Script.query.source(for: .apple)) }
    static var cover: NSAppleScript? { NSAppleScript(source: Script.cover.source(for: .apple)) }
    static var accessCheck: NSAppleScript? { NSAppleScript(source: Script.access.source(for: .apple)) }
    static var spotifyScripts: [NSAppleScript?] {
        let commands: [Script] = [.query, .cover, .access] + Action.allCases.map { .transport($0) }
        return commands.map { NSAppleScript(source: $0.source(for: .spotify)) }
    }
}

/// Spotify supplies a remote image location. Keep requests, including redirects,
/// on Spotify's HTTPS image hosts without using the user's browser session.
enum SpotifyCover {
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
            url.user == nil, url.password == nil, url.port == nil || url.port == 443
        else { return false }
        return host == "i.scdn.co" || host.hasSuffix(".spotifycdn.com")
    }
}
