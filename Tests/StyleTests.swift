import Cocoa

@MainActor
func testStyles() {
    let suite = "SorivaloStyles-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let p = Preferences(defaults: defaults)
    expect(
        p.orb == .ferro && p.lyrics == .words && p.light == .coastline,
        "fresh setup and skipped style choices use Ferrofluid, Words and Coastline")
    p.orb = .lava
    p.light = .bars
    p.lyrics = .messages
    expect(SongStyles.next(p) == SongStyles(), "shuffle is opt-in")
    p.shuffleLights = true
    p.shuffleLyrics = true
    p.shuffleOrb = true
    var distinct = true
    for _ in 0..<60 {
        let previous = (p.visibleLyrics, p.visibleOrb, p.visibleLight)
        p.songStyles = SongStyles.next(p)
        distinct =
            distinct && p.visibleLyrics != previous.0 && p.visibleOrb != previous.1
            && p.visibleLight != previous.2 && p.visibleLyrics != .off && p.visibleOrb != .off
            && p.visibleLight != .off
    }
    expect(distinct, "shuffle changes each enabled style without turning effects off")
    p.shuffleLyrics = false
    p.shuffleLights = false
    p.shuffleOrb = false
    expect(
        p.visibleOrb == .lava && p.visibleLight == .bars && p.visibleLyrics == .messages,
        "disabling shuffle restores manual choices")
    p.shuffleLights = true
    p.shuffleLyrics = true
    p.shuffleOrb = true
    p.visualizerOnly = true
    p.songStyles = SongStyles.next(p)
    expect(p.visibleLyrics == .off && p.songStyles.lyrics == nil, "visualizer never reveals shuffled lyrics")
    p.visualizerOnly = false
    p.chooseOrb(.off)
    p.chooseLyrics(.off)
    p.light = .off
    expect(SongStyles.next(p) == SongStyles(), "manual off choices take priority over shuffle")
    p.source = .local
    expect(p.visibleOrb == .off, "explicit 3D off survives a missing lyric file")
    expect(
        CustomColors.parse(" #0affC6 ") == 0x0affc6 && CustomColors.parse("00AA77") == 0xaa77
            && CustomColors.parse("-12345") == nil && CustomColors.parse("12FF99xx") == nil,
        "hex input validation")
    expect(
        CustomColors.value(rgb(0x29c6ff)) == 0x29c6ff && CustomColors.hex(0x12) == "#000012",
        "color wheel and hex values round-trip in sRGB")
    p.customColors = CustomColors([0x99bbff, 0x22ffff, 0xef3588])
    p.colors = .custom
    p.showWordLine = false
    p.wordMotion = .drag
    let loaded = Preferences(defaults: defaults)
    expect(!loaded.showWordLine && loaded.wordMotion == .drag, "persist caption and transition choices")
    expect(
        loaded.orb == .off && loaded.lyrics == .off && loaded.light == .off,
        "new welcome defaults preserve saved Off choices")
    expect(
        loaded.customColors.values == p.customColors.values && loaded.colors == .custom && loaded.shuffleLyrics
            && loaded.shuffleLights && loaded.shuffleOrb && loaded.songStyles == SongStyles(),
        "save the palette and shuffle settings without saving random styles")
    let stage = Stage()
    stage.sleeve = Sleeve(Artwork.placeholder)
    expect(stage.sleeve.colors.id == Palette.silver.id, "missing cover uses neutral silver")
    stage.sleeve.scheme = .custom
    stage.sleeve.custom = p.customColors.palette
    let before = stage.edgeTexture(aspect: 1.5, height: 128)
    stage.sleeve.custom = CustomColors().palette
    expect(before !== stage.edgeTexture(aspect: 1.5, height: 128), "custom color edits invalidate cached glow")
}

@MainActor
func testStyleTour() {
    let suite = "Tour-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let p = Preferences(defaults: store)
    p.orb = .plasma
    p.light = .corners
    p.lyrics = .paper
    let session = ListeningSession(p)
    p.changed = { [weak session] in session?.apply() }
    defer { session.stop() }
    session.apply()
    session.toggleTour(at: 10)
    for (i, step) in StyleTour.sequence.enumerated() {
        let frame = session.frame(at: 10 + Double(i) * 4)
        expect(
            frame.orb == step.orb && frame.lyrics == step.lyrics && frame.light == step.light
                && frame.visualizerOnly == (step.lyrics == .off), "style tour step \(i + 1)")
        expect(
            p.tourCaption?.contains(step.orb.rawValue) == true && p.orb == .plasma,
            "tour names the active scene without overwriting choices")
    }
    let restored = session.frame(at: 34)
    expect(
        restored.lyrics == .paper && restored.light == .corners && restored.orb == .plasma
            && p.tourCaption == nil && !session.touring, "tour finishes and restores styles at 24 seconds")
    p.lyrics = .off
    p.light = .off
    session.toggleTour(at: 40)
    let quiet = session.frame(at: 46)
    expect(quiet.lyrics == .off && quiet.light == .off, "tour keeps disabled effects off")
    p.chooseOrb(.retro)
    expect(!session.touring && session.frame(at: 50).orb == .retro, "manual edits cancel the tour")
    session.toggleTour(at: 53)
    session.toggleTour(at: 54)
    expect(!session.touring && p.tourCaption == nil, "repeat shortcut ends tour")
}
