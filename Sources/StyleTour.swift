/// A short walkthrough on the current song. These choices never enter
/// UserDefaults or the per-song shuffle, and have no effect on transport.
struct StyleTour: Equatable {
    let orb: Orb
    let lyrics: Typography
    let light: Lighting

    static let sequence = [
        StyleTour(orb: .ferro, lyrics: .words, light: .coastline),
        StyleTour(orb: .retro, lyrics: .messages, light: .bars),
        StyleTour(orb: .torus, lyrics: .sky, light: .glass),
        StyleTour(orb: .lathe, lyrics: .drift, light: .wave),
        StyleTour(orb: .tesla, lyrics: .off, light: .stars),
        StyleTour(orb: .lava, lyrics: .off, light: .pulse),
    ]

    static func step(at elapsed: Double) -> Self? {
        guard elapsed >= 0, elapsed < Double(sequence.count) * 4 else { return nil }
        return sequence[Int(elapsed / 4)]
    }
}
