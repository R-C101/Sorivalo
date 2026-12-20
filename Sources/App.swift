import Cocoa
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Sorivalo: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var panel: NSPanel!
    private let canvas = Canvas()
    private let dock = Canvas()
    private var icon: NSStatusItem!
    private var footer: NSHostingView<ControlBar>!
    private var playerGuide: NSHostingView<PlayerGuide>?
    private var clock: CADisplayLink?
    private var lastMove = 0.0
    private var pendingOverlay = false
    private let defaults = Preferences()
    private lazy var session = ListeningSession(defaults)
    private lazy var commands = Commands(defaults: defaults, session: session, owner: self)
    private let settings = SettingsWindow()
    private lazy var library = MusicLibrary()
    private var libraryWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var transcript: NSPanel?
    private var monitor: Any?
    private weak var titleScreen: LaunchTitle?
    private var pendingFiles = [URL]()
    private var now: Double { CACurrentMediaTime() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 690),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.contentMinSize = NSSize(width: 880, height: 540)
        window.title = "Sorivalo"
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = canvas
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.acceptsMouseMovedEvents = true
        canvas.openAudio = { [weak self] in self?.session.openFiles($0) }
        canvas.registerForDraggedTypes([.fileURL])

        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        dock.overlay = true
        panel.contentView = dock

        icon = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        icon.button?.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "Sorivalo")
        icon.button?.toolTip = "Sorivalo"
        footer = NSHostingView(rootView: ControlBar(p: defaults) { [weak self] in self?.run($0) })
        footer.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(footer)
        NSLayoutConstraint.activate([
            footer.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            footer.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -27),
        ])
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown]) {
            [weak self] event in
            if let self {
                self.lastMove = self.now
                if event.type == .keyDown { self.titleScreen?.dismiss() }
            }
            return event
        }
        let sample = canvas.stage.sleeve
        let fallback = Sleeve(Artwork.placeholder)
        session.onSleeve = { [weak self] sleeve in
            guard let self else { return }
            var art = sleeve ?? (self.defaults.source == .preview ? sample : fallback)
            art.scheme = self.defaults.colors
            art.custom = self.defaults.customColors.palette
            self.defaults.albumPalette = art.album
            self.canvas.stage.sleeve = art
            self.dock.stage.sleeve = art
        }
        session.onError = { [weak self] title, message in
            guard let self else { return }
            if self.panel.isVisible { self.showWindow() }
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.beginSheetModal(for: NSApp.keyWindow ?? self.window)
        }
        defaults.changed = { [weak self] in
            guard let self, self.setupWindow == nil else { return }
            self.lastMove = self.now
            var art = self.canvas.stage.sleeve
            if self.defaults.colors != art.scheme || art.custom.id != self.defaults.customColors.palette.id {
                art.scheme = self.defaults.colors
                art.custom = self.defaults.customColors.palette
                self.canvas.stage.sleeve = art
                self.dock.stage.sleeve = art
            }
            self.session.apply()
            self.refreshRate()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(playerLaunched(_:)),
            name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        if !defaults.setupComplete && pendingFiles.isEmpty {
            let main = NSMenu()
            let menu = NSMenu(title: "Sorivalo")
            main.addItem(withTitle: "Sorivalo", action: nil, keyEquivalent: "").submenu = menu
            menu.addItem(
                withTitle: "Quit Sorivalo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            NSApp.mainMenu = main
            showSetup(firstLaunch: true)
        } else {
            let launchingFile = !pendingFiles.isEmpty
            startListening()
            if !launchingFile {
                if let libraryWindow, libraryWindow.isVisible, let host = libraryWindow.contentView {
                    showTitle(over: host)
                } else {
                    showTitle(over: panel.isVisible ? dock : canvas)
                }
            }
        }
    }

    private func showTitle(over host: NSView) {
        titleScreen?.dismiss()
        titleScreen = LaunchTitle.present(
            over: host, style: defaults.launchStyle, reduced: defaults.reduceMotion)
    }

    private func showSetup(firstLaunch: Bool) {
        if let setupWindow {
            setupWindow.makeKeyAndOrderFront(nil)
            return
        }
        settings.hide()
        let setup = NSWindow(
            contentRect: NSRect(origin: .zero, size: OnboardingView.size),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        setup.isReleasedWhenClosed = false
        setup.titlebarAppearsTransparent = true
        setup.titleVisibility = .hidden
        setup.isMovableByWindowBackground = true
        setup.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        setup.title = "Welcome to Sorivalo"
        let hosting = NSHostingView(
            rootView: SetupFlow(
                p: defaults,
                checkMusic: { [session] source in try await session.checkMusicAccess(for: source) },
                finish: { [weak self] source, beats in
                    guard let self else { return }
                    // A denied Automation check stops polling. Re-selecting
                    // that same player after granting access needs a restart.
                    let resumePolling = source == self.defaults.source && self.defaults.transportBlocked
                    if source.isExternal { self.defaults.setBlocked(false, for: source) }
                    // Apply an explicit opt-out before switching players so
                    // activation never briefly restores a previous choice.
                    if source.isExternal && !beats { self.session.setSystemBeats(false) }
                    self.defaults.setupComplete = true
                    self.defaults.source = source
                    self.titleScreen?.dismiss()
                    self.setupWindow?.orderOut(nil)
                    self.setupWindow = nil
                    if firstLaunch {
                        self.startListening(showGuide: true)
                    } else {
                        self.defaults.changed?()
                        if resumePolling { self.session.reload() }
                        if source == .local { self.showLibrary() } else { self.showWindow() }
                    }
                    if source.isExternal && beats {
                        self.session.setSystemBeats(true, retry: true)
                    }
                }))
        hosting.safeAreaRegions = []
        let host = LaunchTitle.container(for: hosting, size: OnboardingView.size)
        setup.contentView = host
        setupWindow = setup
        setup.center()
        setup.makeKeyAndOrderFront(nil)
        if firstLaunch { showTitle(over: host) }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func startListening(showGuide: Bool = false) {
        commands.install(icon)
        if !pendingFiles.isEmpty {
            // Establish the local source before starting playback, even when
            // Local was already the saved choice on a cold Finder launch.
            defaults.source = .local
            session.openFiles(pendingFiles)
            pendingFiles.removeAll()
        }
        session.apply()
        let needsLibrary = defaults.source == .local && defaults.queue.current == nil
        if showGuide {
            showPlayerGuide()
            if needsLibrary { showLibrary() }
        } else if needsLibrary {
            showWindow()
            showLibrary()
        } else if defaults.startup == .overlay {
            showOverlay()
        } else {
            showWindow()
            if defaults.startup == .fullScreen { window.toggleFullScreen(nil) }
        }
    }

    private func showPlayerGuide() {
        settings.hide()
        showWindow()
        guard playerGuide == nil else { return }
        let guide = NSHostingView(
            rootView: PlayerGuide(p: defaults) { [weak self] command in
                self?.run(command)
            })
        guide.sizingOptions = []
        guide.frame = canvas.bounds
        guide.autoresizingMask = [.width, .height]
        footer.isHidden = true
        canvas.addSubview(guide, positioned: .above, relativeTo: footer)
        playerGuide = guide
    }

    private func dismissPlayerGuide() {
        guard let playerGuide else { return }
        playerGuide.removeFromSuperview()
        self.playerGuide = nil
        footer.isHidden = false
        lastMove = now
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        titleScreen?.dismiss()
        if window == nil {
            pendingFiles.append(contentsOf: urls)
        } else if setupWindow != nil && !defaults.setupComplete {
            setupWindow?.orderOut(nil)
            setupWindow = nil
            pendingFiles = urls
            startListening()
        } else {
            session.openFiles(urls)
        }
    }

    @objc private func motionChanged() { session.updateMotion() }
    func run(_ command: Command) {
        switch command {
        case .guide: showPlayerGuide()
        case .finishGuide: dismissPlayerGuide()
        case .setup:
            dismissPlayerGuide()
            showSetup(firstLaunch: false)
        case .retryAudio: session.setSystemBeats(true, retry: true)
        case .retryMusic:
            let source = defaults.source
            guard source.isExternal else { return }
            Task {
                do {
                    try await session.checkMusicAccess(for: source)
                    session.confirmedPlayerAccess(source)
                    if defaults.source == source { session.reload() }
                } catch Music.Failure.notInstalled {
                    guard defaults.source == source else { return }
                    session.onError?(
                        "\(source.rawValue) isn’t installed",
                        "Install the \(source.appName) app on this Mac and try again.")
                } catch {
                    guard defaults.source == source else { return }
                    session.onError?(
                        "\(source.rawValue) access is unavailable",
                        "Open \(source.appName) and check Sorivalo in Privacy & Security → Automation.")
                }
            }
        case .support: settings.show(defaults, tab: .support) { [weak self] in self?.run($0) }
        case .visualSettings: settings.show(defaults, tab: .visuals) { [weak self] in self?.run($0) }
        case .settings:
            dismissPlayerGuide()
            settings.show(defaults) { [weak self] in self?.run($0) }
        case .fullVisualizer:
            dismissPlayerGuide()
            if panel.isVisible { showWindow() }
            defaults.visualizerOnly = true
            if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        case .fullscreen:
            dismissPlayerGuide()
            window.toggleFullScreen(nil)
        case .overlay: showOverlay()
        case .library: showLibrary()
        case .addFolders:
            showLibrary()
            guard let libraryWindow else { return }
            let dialog = NSOpenPanel()
            dialog.title = "Add music folders"
            dialog.message = "Sorivalo remembers these folders and looks for music in their subfolders."
            dialog.prompt = "Add to Library"
            dialog.canChooseDirectories = true
            dialog.canChooseFiles = false
            dialog.allowsMultipleSelection = true
            dialog.beginSheetModal(for: libraryWindow) { [weak self] result in
                if result == .OK { self?.library.addFolders(dialog.urls) }
            }
        case .openAudio:
            if panel.isVisible { showWindow() }
            let dialog = NSOpenPanel()
            dialog.title = "Open audio files"
            dialog.allowedContentTypes = LocalMetadata.types
            dialog.allowsMultipleSelection = true
            dialog.beginSheetModal(for: NSApp.keyWindow ?? window) { [weak self] result in
                if result == .OK { self?.session.openFiles(dialog.urls) }
            }
        case .file(let index): session.selectFile(index)
        case .seek(let time): session.seekFile(time)
        case .transport(let direction):
            if defaults.source == .local && defaults.queue.current == nil {
                run(.library)
            } else {
                session.transport(direction)
            }
        case .audio: session.toggleAudio()
        case .reload: session.reload()
        case .transcript: showTranscript()
        case .importFile:
            if panel.isVisible { showWindow() }
            let dialog = NSOpenPanel()
            dialog.title = "Import timed lyrics"
            dialog.message =
                "Choose an LRC or TTML file with timestamps for the current song. Your audio file stays unchanged."
            dialog.allowedContentTypes = ["lrc", "ttml"].compactMap { UTType(filenameExtension: $0) }
            dialog.allowsMultipleSelection = false
            dialog.beginSheetModal(for: NSApp.keyWindow ?? window) { [weak self] result in
                if result == .OK, let url = dialog.url { self?.session.importLyrics(url) }
            }
        }
    }

    private func showLibrary() {
        settings.hide()
        if libraryWindow == nil {
            let browser = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 690, height: 530),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            browser.title = "Music Library"
            browser.isReleasedWhenClosed = false
            browser.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            browser.contentMinSize = NSSize(width: 590, height: 360)
            let content = NSHostingView(
                rootView: LibraryView(
                    library: library, queue: defaults.queue,
                    chooseFolders: { [weak self] in self?.run(.addFolders) },
                    play: { [weak self] songs, index in
                        guard let self else { return }
                        self.session.playLibrary(songs, startingAt: index)
                        if !self.panel.isVisible { self.showWindow() }
                    }))
            browser.contentView = LaunchTitle.container(for: content, size: browser.contentLayoutRect.size)
            browser.center()
            browser.setFrameAutosaveName("RimlightLibrary")
            libraryWindow = browser
        }
        NSApp.activate(ignoringOtherApps: true)
        libraryWindow?.makeKeyAndOrderFront(nil)
    }

    private func showTranscript() {
        guard !defaults.transcript.isEmpty else { return }
        if panel.isVisible { showWindow() }
        if transcript == nil {
            let sheet = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 530),
                styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
            sheet.title = "Lyrics · Manual scroll"
            sheet.contentView = NSHostingView(rootView: Transcript(p: defaults))
            sheet.isReleasedWhenClosed = false
            sheet.center()
            transcript = sheet
        }
        transcript?.makeKeyAndOrderFront(nil)
    }

    func showWindow() {
        pendingOverlay = false
        panel.orderOut(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        lastMove = now
        attachClock(to: canvas)
    }

    private func showOverlay() {
        dismissPlayerGuide()
        if window.styleMask.contains(.fullScreen) {
            pendingOverlay = true
            window.toggleFullScreen(nil)
            return
        }
        guard let screen = window.screen ?? NSScreen.main else { return }
        transcript?.orderOut(nil)
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        window.orderOut(nil)
        attachClock(to: dock)
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        if pendingOverlay {
            pendingOverlay = false
            showOverlay()
        }
    }
    @objc private func playerLaunched(_ notification: Notification) {
        guard setupWindow == nil, defaults.transportBlocked,
            let player = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            player.bundleIdentifier == defaults.source.bundleID
        else { return }
        session.recheckPlayerAccess()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if setupWindow == nil && defaults.transportBlocked { session.recheckPlayerAccess() }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel.isVisible, let screen = panel.screen ?? NSScreen.main {
            panel.setFrame(screen.frame, display: true)
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let setupWindow { setupWindow.makeKeyAndOrderFront(nil) } else { showWindow() }
        return true
    }
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        titleScreen?.dismiss()
        clock?.invalidate()
        if let monitor { NSEvent.removeMonitor(monitor) }
        session.stop()
    }
    private func attachClock(to view: Canvas) {
        clock?.invalidate()
        (view === dock ? canvas : dock).suspend()
        let link = view.displayLink(target: self, selector: #selector(tick))

        link.add(to: .main, forMode: .common)
        clock = link
        refreshRate()
        tick()
    }
    private func refreshRate() {
        let rate: Float = defaults.lightweight ? 30 : 60
        clock?.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: rate, preferred: rate)
    }
    @objc private func tick() {
        let overlay = panel.isVisible
        let view = overlay ? dock : canvas
        let f = session.frame(at: now)
        let hide =
            defaults.autoHide && playerGuide == nil
            && (window.styleMask.contains(.fullScreen) || f.visualizerOnly)
            && now - lastMove > 3
            && (NSApp.keyWindow === window || !NSApp.isActive)
            && (f.visualizerOnly || !footer.frame.contains(window.mouseLocationOutsideOfEventStream))
        if canvas.controls == hide {
            canvas.controls = !hide
            NSAnimationContext.runAnimationGroup { context in
                context.duration = f.reduced ? 0 : 0.20
                footer.animator().alphaValue = hide ? 0 : 1
            }
        }
        if overlay {
            let hidden = defaults.hidePaused && !defaults.playing
            if dock.isHidden != hidden {
                dock.isHidden = hidden
                if hidden { dock.suspend() }
            }
            if hidden { return }
        }
        view.present(f)
    }
}

private struct Transcript: View {
    @ObservedObject var p: Preferences
    var body: some View {
        ScrollView {
            Text(p.transcript.isEmpty ? "No transcript available" : p.transcript)
                .font(.system(size: 21, weight: .medium)).lineSpacing(9).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(28)
        }.frame(minWidth: 300, minHeight: 320).id(p.transcript)
    }
}
