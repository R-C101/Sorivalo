import AppKit
import ImageIO
import OSAKit
import QuartzCore

struct Track: Equatable, Sendable {
    let name: String
    let artist: String
    let album: String
    let duration: Double
    static let sample = Track(name: "Afterglow", artist: "Low Orbit", album: "Horizon", duration: 20)
}

/// Music can wait on Apple Events or an Automation prompt for several seconds.
/// A dedicated serial executor keeps that work off AppKit's main thread and
/// prevents two operations from using the same AppleScript instance at once.
actor Music {
    struct Snapshot: Sendable {
        let track: Track
        let position: Double
        let playing: Bool
        let sampledAt: CFTimeInterval
    }

    enum Failure: Error {
        case idle
        case permission
        case unavailable(Int, String)
    }

    enum Action: String, CaseIterable, Sendable {
        case previous = "previous track"
        case playPause = "playpause"
        case next = "next track"

        var source: String {
            """
            tell application "Music"
                with timeout of 2 seconds
                    \(rawValue)
                    return true
                end timeout
            end tell
            """
        }
    }

    private let queue = DispatchSerialQueue(label: "Rimlight.Music", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let language: OSALanguageInstance?
    private var scripts: [String: OSAScript] = [:]

    init() {
        // Create the engine when the app creates its controller. Compiling
        // scripts or contacting Music waits until the user enables live mode.
        if let appleScript = OSALanguage(forName: "AppleScript"), appleScript.isThreadSafe {
            language = OSALanguageInstance(language: appleScript)
        } else {
            language = nil
        }
    }

    func read() throws -> Snapshot {
        let result = try execute(Self.querySource)
        return try Self.snapshot(from: result, at: CACurrentMediaTime())
    }

    func perform(_ action: Action) throws {
        _ = try execute(action.source)
    }

    func artwork(maxPixels: Int) -> CGImage? {
        guard let data = try? execute(Self.artworkSource).data,
            data.count > 32,
            let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }

        // Decode a bounded thumbnail here. Deferring image decompression to
        // the first draw can stall a frame when the source is a 4K cover.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func execute(_ source: String) throws -> NSAppleEventDescriptor {
        try Task.checkCancellation()
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
        else { throw Failure.idle }
        guard let language else {
            throw Failure.unavailable(-1, "AppleScript is unavailable")
        }

        let script =
            scripts[source] ?? OSAScript(source: source, from: nil, languageInstance: language, using: [])
        var error: NSDictionary?
        guard let result = script.executeAndReturnError(&error) else {
            let code = error?[OSAScriptErrorNumber] as? Int ?? 0
            if code == -1743 { throw Failure.permission }
            let message =
                error?[OSAScriptErrorBriefMessage] as? String
                ?? error?[OSAScriptErrorMessage] as? String
                ?? "Music did not respond"
            throw Failure.unavailable(code, message)
        }
        scripts[source] = script
        return result
    }

    static func snapshot(from reply: NSAppleEventDescriptor, at sampledAt: CFTimeInterval) throws -> Snapshot {
        guard reply.numberOfItems == 6,
            let title = reply.atIndex(1)?.stringValue, !title.isEmpty
        else { throw Failure.idle }
        let duration = reply.atIndex(4)?.doubleValue ?? 0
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

    // Use the Music dictionary's named properties in the logged-in session.
    // Cloud tracks may not have a resolvable library ID. A missing album,
    // artist, or duration must not discard a valid playback position.
    private static let querySource = """
        tell application "Music"
            with timeout of 3 seconds
                set playbackState to get player state
                if playbackState is stopped then return {}
                set songTitle to get name of current track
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
            end timeout
        end tell
        """

    private static let artworkSource = """
        tell application "Music"
            with timeout of 2 seconds
                return raw data of artwork 1 of current track
            end timeout
        end tell
        """

    // Diagnostic scripts for the command-line compile check. They are never
    // used to poll the player or shared with the background executor.
    static var query: NSAppleScript? { NSAppleScript(source: querySource) }
    static var cover: NSAppleScript? { NSAppleScript(source: artworkSource) }
}
