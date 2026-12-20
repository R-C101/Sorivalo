import AppKit

@MainActor
final class Commands: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private let p: Preferences
    private unowned let owner: Sorivalo
    private let session: ListeningSession
    private var checks = [NSMenuItem: () -> Bool]()
    private var actions = [NSMenuItem: () -> Void]()

    init(defaults: Preferences, session: ListeningSession, owner: Sorivalo) {
        p = defaults
        self.session = session
        self.owner = owner
    }
    private func item(
        _ menu: NSMenu, _ title: String, _ key: String = "", checked: (() -> Bool)? = nil,
        action: @escaping () -> Void
    ) {
        let i = menu.addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: key)
        i.target = self
        actions[i] = action
        checks[i] = checked
        menu.delegate = self
    }
    private func submenu(_ parent: NSMenu, _ title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        parent.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        return menu
    }
    @objc private func choose(_ sender: NSMenuItem) { actions[sender]?() }
    func menuNeedsUpdate(_ menu: NSMenu) {
        for i in menu.items {
            if let check = checks[i] { i.state = check() ? .on : .off }
        }
    }
    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.title {
        case "System Beats": return p.canStartBeats || p.audio
        case "Previous", "Play / Pause", "Next": return !p.transportBlocked
        default: return true
        }
    }
    private func playback(_ menu: NSMenu) {
        for source in PlaybackSource.allCases where source.isExternal {
            item(menu, source.rawValue, checked: { [p] in p.source == source }) { [p] in p.source = source }
        }
        item(menu, "Music Library…") { [weak owner] in owner?.run(.library) }
        item(menu, "Open Local Files…") { [weak owner] in owner?.run(.openAudio) }
        item(menu, "Silent Preview", checked: { [p] in p.source == .preview }) { [p] in p.source = .preview }
        item(menu, "System Beats", checked: { [p] in p.audio }) { [session] in session.toggleAudio() }
        item(menu, "Previous") { [session] in session.transport(-1) }
        item(menu, "Play / Pause", " ") { [weak owner] in owner?.run(.transport(0)) }
        item(menu, "Next") { [session] in session.transport(1) }
    }
    private func display(_ menu: NSMenu) {
        item(menu, "Show Listening Window", "1") { [weak owner] in owner?.showWindow() }
        item(menu, "Desktop Overlay", "2") { [weak owner] in owner?.run(.overlay) }
        item(menu, "Visualizer Only", "3", checked: { [p] in p.visualizerOnly }) { [p] in
            p.visualizerOnly.toggle()
        }
        item(menu, "Full Screen Visualizer") { [weak owner] in owner?.run(.fullVisualizer) }
        item(menu, "Style Tour (24 Seconds)", "5", checked: { [session] in session.touring }) {
            [session] in session.toggleTour()
        }
        let backgrounds = submenu(menu, "Background")
        for option in Backdrop.allCases {
            item(backgrounds, option.rawValue, checked: { [p] in p.background == option }) { [p] in
                p.background = option
            }
        }
        let type = submenu(menu, "Lyrics")
        for style in Typography.allCases {
            item(type, style.rawValue, checked: { [p] in p.visibleLyrics == style }) { [p] in
                p.chooseLyrics(style)
            }
        }
        type.addItem(.separator())
        item(type, "Show Full Line", checked: { [p] in p.showWordLine }) { [p] in p.showWordLine.toggle() }
        let transitions = submenu(type, "Word Transition")
        for motion in WordMotion.allCases {
            item(transitions, motion.rawValue, checked: { [p] in p.wordMotion == motion }) { [p] in
                p.wordMotion = motion
            }
        }
        let edge = submenu(menu, "Lights")
        for effect in Lighting.allCases {
            item(edge, effect.rawValue, checked: { [p] in p.visibleLight == effect }) { [p] in p.light = effect
            }
        }
        let ball = submenu(menu, "3D")
        for orb in Orb.allCases {
            item(ball, orb.rawValue, checked: { [p] in p.visibleOrb == orb }) { [p] in p.chooseOrb(orb) }
        }
        item(menu, "Center Visuals", checked: { [p] in !p.artwork || p.visualizerOnly }) { [p] in
            if p.visualizerOnly {
                p.visualizerOnly = false
                p.artwork = true
            } else {
                p.artwork.toggle()
            }
        }
    }
    func install(_ icon: NSStatusItem) {
        let main = NSMenu()
        let status = NSMenu()
        let app = submenu(main, "Sorivalo")
        item(app, "About Sorivalo") { NSApp.orderFrontStandardAboutPanel(nil) }
        item(app, "Support and Credits…") { [weak owner] in owner?.run(.support) }
        app.addItem(.separator())
        item(app, "Settings…", ",") { [weak owner] in owner?.run(.settings) }
        app.addItem(.separator())
        item(app, "Quit Sorivalo", "q") { NSApp.terminate(nil) }
        let file = submenu(main, "File")
        item(file, "Music Library…", "4") { [weak owner] in owner?.run(.library) }
        item(file, "Add Music Folder…", "d") { [weak owner] in owner?.run(.addFolders) }
        item(file, "Open Audio Files…", "l") { [weak owner] in owner?.run(.openAudio) }
        file.addItem(
            withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = submenu(main, "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        playback(submenu(main, "Playback"))
        let view = submenu(main, "View")
        display(view)
        item(view, "Toggle Full Screen", "f") { [weak owner] in owner?.run(.fullscreen) }
        let lyrics = submenu(main, "Lyrics")
        item(lyrics, "Import Timed Lyrics…", "o") { [weak owner] in owner?.run(.importFile) }
        item(lyrics, "Show Transcript", "t") { [weak owner] in owner?.run(.transcript) }
        item(lyrics, "Reload Current Song", "r") { [session] in session.reload() }

        item(lyrics, "Lyrics 0.1 s Earlier", "]") { [p] in p.shift(0.1) }
        item(lyrics, "Lyrics 0.1 s Later", "[") { [p] in p.shift(-0.1) }
        item(lyrics, "Reset Timing", "0") { [p] in p.offset = 0 }
        NSApp.mainMenu = main
        display(status)
        status.addItem(.separator())
        playback(status)
        status.addItem(.separator())
        item(status, "Settings…") { [weak owner] in owner?.run(.settings) }
        item(status, "Support and Credits…") { [weak owner] in owner?.run(.support) }
        item(status, "Quit Sorivalo") { NSApp.terminate(nil) }
        icon.menu = status
    }
}
