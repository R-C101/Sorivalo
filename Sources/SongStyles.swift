import Foundation

/// The user's chosen styles stay in Preferences. These overrides live for
/// one song, so switching shuffle off always recovers the manual choice.
struct SongStyles: Equatable {
    var lyrics: Typography?
    var light: Lighting?
    var orb: Orb?

    private static func different<T: CaseIterable & Equatable>(_ current: T, excluding off: T) -> T? {
        T.allCases.filter { $0 != current && $0 != off }.randomElement()
    }

    @MainActor
    static func next(_ p: Preferences) -> SongStyles {
        var next = SongStyles()
        if p.shuffleLyrics && p.visibleLyrics != .off {
            next.lyrics = different(p.visibleLyrics, excluding: .off)
        }
        if p.shuffleLights && p.visibleLight != .off {
            next.light = different(p.visibleLight, excluding: .off)
        }
        if p.shuffleOrb && p.visibleOrb != .off {
            next.orb = different(p.visibleOrb, excluding: .off)
        }
        return next
    }
}
