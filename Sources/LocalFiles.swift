import AVFoundation
import Cocoa
import UniformTypeIdentifiers

struct LocalMetadata {
    let track: Track
    let sleeve: Sleeve?
    let lyrics: Score

    static let extensions = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "caf"]
    static let types = extensions.compactMap { UTType(filenameExtension: $0) }

    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }

    static func timedLyrics(at url: URL, duration: Double) -> Score? {
        guard !Task.isCancelled,
            let resource = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
            resource.isRegularFile == true, let size = resource.fileSize, size < 2_000_000,
            let data = try? Data(contentsOf: url)
        else { return nil }
        if url.pathExtension.lowercased() == "ttml" { return Score.ttml(data) }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return Score.lrc(text, duration: duration)
    }

    static func sidecar(for url: URL, duration: Double) -> Score? {
        for ext in ["ttml", "lrc", "TTML", "LRC"] {
            let path = url.deletingPathExtension().appendingPathExtension(ext)
            if var score = timedLyrics(at: path, duration: duration), !score.cues.isEmpty {
                score.source = "Local \(ext.uppercased())"
                return score
            }
        }
        return nil
    }

    // Keep file I/O off the main actor without detaching it from the
    // parent task's cancellation when the listener skips to another song.
    static func importLyrics(at url: URL, duration: Double) async -> Score? {
        timedLyrics(at: url, duration: duration)
    }

    static func read(_ url: URL, duration: Double, limit: Int) async -> LocalMetadata {
        let asset = AVURLAsset(url: url)
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        func item(_ key: AVMetadataKey) -> AVMetadataItem? {
            metadata.first { $0.commonKey == key }
        }
        func string(_ key: AVMetadataKey) async -> String {
            guard let value = try? await item(key)?.load(.stringValue) else { return "" }
            return String(value.prefix(1024)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let title = await string(.commonKeyTitle)
        let artist = await string(.commonKeyArtist)
        let album = await string(.commonKeyAlbumName)
        let track = Track(
            name: title.isEmpty ? url.deletingPathExtension().lastPathComponent : title,
            artist: artist, album: album, duration: duration)
        var cover: Sleeve?
        if !Task.isCancelled, let data = try? await item(.commonKeyArtwork)?.load(.dataValue) {
            cover = await ArtworkDecoder.shared.sleeve(data, limit: limit)
        }
        if cover == nil {
            for name in ["cover.jpg", "cover.png", "folder.jpg"] {
                guard !Task.isCancelled else { break }
                let url = url.deletingLastPathComponent().appendingPathComponent(name)
                if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 32_000_000,
                    let data = try? Data(contentsOf: url),
                    let decoded = await ArtworkDecoder.shared.sleeve(data, limit: limit)
                {
                    cover = decoded
                    break
                }
            }
        }
        var lyrics = sidecar(for: url, duration: duration) ?? Score()
        if !Task.isCancelled, lyrics.cues.isEmpty, let body = try? await asset.load(.lyrics), !body.isEmpty,
            !Task.isCancelled, body.utf8.count <= 2_000_000
        {
            let timed = Score.lrc(body, duration: duration)
            lyrics = timed.cues.isEmpty ? Score(plain: body) : timed
            lyrics.source = "Embedded"
        }
        return LocalMetadata(track: track, sleeve: cover, lyrics: lyrics)
    }
}

/// File paths and playback state live only for the lifetime of this session.
@MainActor
final class LocalQueue: ObservableObject {
    @Published private(set) var urls = [URL]()
    @Published private(set) var index = 0
    @Published var duration = 0.0
    @Published var position = 0.0
    var current: URL? { urls.indices.contains(index) ? urls[index] : nil }

    func replace(_ files: [URL]) {
        urls = files.filter(LocalMetadata.accepts)
        select(0)
    }
    /// Folder scans have already validated every entry. Share the array
    /// until the browser filter changes, even for very large collections.
    func useLibrary(_ files: [URL], startingAt index: Int) {
        urls = files
        select(index)
    }
    func select(_ i: Int) {
        index = urls.indices.contains(i) ? i : 0
        duration = 0
        position = 0
    }
    func adjacent(_ step: Int, wrap: Bool) -> Int? {
        guard !urls.isEmpty else { return nil }
        let target = index + step
        if urls.indices.contains(target) { return target }
        return wrap ? (target < 0 ? urls.count - 1 : 0) : nil
    }
}
