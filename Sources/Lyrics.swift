import Foundation

struct Record: Decodable {
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double
    let syncedLyrics: String?
    let hasWordSync: Bool?
    let lyricsfile: String?
    var plainLyrics: String? = nil

    var score: Score {
        if hasWordSync != false, let yaml = lyricsfile, let score = Score.words(yaml) { return score }
        let timed = Score.lrc(syncedLyrics ?? "", duration: duration)
        if !timed.cues.isEmpty { return timed }
        return Score(plain: plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }
}

enum Lyrics {
    static func normalized(_ text: String) -> String {
        text.folding(
            options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
        )
        .filter { $0.isLetter || $0.isNumber }
    }

    private static func contributors(_ artist: String) -> [String] {
        artist.replacingOccurrences(of: " & ", with: ", ")
            .components(separatedBy: ", ").map(normalized).filter { !$0.isEmpty }.sorted()
    }

    static func match(_ records: [Record], _ track: Track) -> Score {
        let title = normalized(track.name)
        let artist = normalized(track.artist)
        let album = normalized(track.album)
        let names = contributors(track.artist)
        let candidates = records.filter {
            abs($0.duration - track.duration) <= 2.5 && normalized($0.trackName) == title
                && (normalized($0.artistName) == artist || contributors($0.artistName) == names)
        }.sorted {
            let a = normalized($0.albumName ?? "") == album
            let b = normalized($1.albumName ?? "") == album
            if a != b { return a }
            return abs($0.duration - track.duration) < abs($1.duration - track.duration)
        }

        var best = Score()
        for candidate in candidates {
            var score = candidate.score
            score.source = "LRCLIB"
            guard !score.cues.isEmpty else {
                if best.cues.isEmpty && best.plain.isEmpty && !score.plain.isEmpty { best = score }
                continue
            }
            if score.hasWordTiming && !score.hasEstimates { return score }
            if best.cues.isEmpty || (!best.hasWordTiming && score.hasWordTiming) { best = score }
        }
        return best
    }

    /// LRCLIB provides line or word timing. AMLL is opt-in since it sends
    /// metadata to a second service. Network failures in one provider must
    /// not discard a usable result from the other.
    static func fetch(_ track: Track, useAMLL: Bool = false) async throws -> Score {
        guard !track.artist.isEmpty, !track.name.isEmpty, track.duration > 0,
            track.duration <= 3600
        else { return Score() }
        async let alternative = useAMLL ? try? amll(track) : nil
        do {
            let primary = try await lrclib(track)
            try Task.checkCancellation()
            if primary.hasWordTiming && !primary.hasEstimates { return primary }
            if let other = await alternative, other.hasWordTiming { return other }
            return primary
        } catch {
            try Task.checkCancellation()
            if let other = await alternative, other.hasWordTiming { return other }
            throw error
        }
    }

    /// Search first to consider word-timed recordings on other releases.
    /// LRCLIB's exact lookup may have only line data for this album.
    private static func lrclib(_ track: Track) async throws -> Score {
        var fields = [
            URLQueryItem(name: "track_name", value: track.name),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        var fallback = Score()
        do {
            if let records: [Record] = try await get("https://lrclib.net/api/search", fields) {
                let best = match(records, track)
                if !best.cues.isEmpty { return best }
                fallback = best
            }
        } catch {
            try Task.checkCancellation()
            if track.album.isEmpty || (error as? URLError)?.code == .resourceUnavailable { throw error }
        }
        guard !track.album.isEmpty else { return fallback }
        fields.append(URLQueryItem(name: "album_name", value: track.album))
        fields.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        do {
            guard let record: Record = try await get("https://lrclib.net/api/get", fields) else {
                return fallback
            }
            let exact = match([record], track)
            return exact.cues.isEmpty && exact.plain.isEmpty ? fallback : exact
        } catch {
            try Task.checkCancellation()
            if !fallback.plain.isEmpty { return fallback }
            throw error
        }
    }

    // https://amll.dev/reference/http-api/native
    private struct SearchResult: Decodable {
        struct Page: Decodable { let items: [Candidate] }
        struct Candidate: Decodable {
            let id: Int64
            let musicNames, artistNames, albumNames: [String]
        }
        let data: Page
    }
    private struct TimedResult: Decodable {
        struct Song: Decodable { let lyrics: String }
        let data: Song
    }

    private static func amll(_ track: Track) async throws -> Score? {
        let fields = [
            URLQueryItem(name: "musicName", value: track.name),
            URLQueryItem(name: "artistName", value: track.artist.components(separatedBy: " & ")[0]),
            URLQueryItem(name: "pageSize", value: "25"),
        ]
        let base = "https://api.amll.dev/v1/lyrics/"
        guard let result: SearchResult = try await get(base + "search", fields, timeout: 3) else {
            return nil
        }
        let candidates = result.data.items.filter {
            $0.musicNames.map(normalized).contains(normalized(track.name))
                && ($0.artistNames.map(normalized).contains(normalized(track.artist))
                    || contributors($0.artistNames.joined(separator: ", ")) == contributors(track.artist))
        }
        // Native search lacks duration. Require a matching album or a single
        // unambiguous title and artist when album tags are unavailable.
        let exact = candidates.first { $0.albumNames.map(normalized).contains(normalized(track.album)) }
        let sole = candidates.count == 1 ? candidates.first : nil
        guard let candidate = exact ?? sole,
            exact != nil || candidate.albumNames.isEmpty || track.album.isEmpty
        else {
            return nil
        }
        let id = URLQueryItem(name: "id", value: String(candidate.id))
        guard let response: TimedResult = try await get(base + "get", [id], timeout: 3),
            var score = Score.ttml(Data(response.data.lyrics.utf8)), score.hasWordTiming,
            let last = score.cues.last, last.end <= track.duration + 2.5
        else { return nil }
        score.source = "AMLL"
        return score
    }

    private static let session = URLSession(configuration: .ephemeral)

    private static func get<T: Decodable>(
        _ path: String, _ fields: [URLQueryItem],
        timeout: Double = 6
    ) async throws -> T? {
        try Task.checkCancellation()
        var parts = URLComponents(string: path)
        parts?.queryItems = fields
        let encoded = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = encoded
        guard let url = parts?.url else { throw URLError(.badURL) }
        var request = URLRequest(
            url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("Rimlight/0.6.1 (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        switch (response as? HTTPURLResponse)?.statusCode {
        case 404: return nil
        case 429: throw URLError(.resourceUnavailable)
        case 200 where data.count < 8_000_000: return try JSONDecoder().decode(T.self, from: data)
        default: throw URLError(.badServerResponse)
        }
    }
}
