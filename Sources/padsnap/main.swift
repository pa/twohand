import AppKit
import PadKit
import Sparkle
import SwiftUI
import os

private let log = Logger(subsystem: "local.padsnap", category: "app")

final class App: NSObject, NSApplicationDelegate {
    private let overlay = Overlay()
    private let settings = Settings.shared
    private let ax = DispatchQueue(label: "padsnap.ax", qos: .userInteractive)
    private var statusItem: NSStatusItem!
    private var toggle: NSMenuItem!
    private var settingsWindow: NSWindow?, setupWindow: NSWindow?
    private var setup: Setup?
    /// On the practice step, gestures go to the setup window and nothing else moves.
    private var practicing: Bool { setup?.step == .practice && setupWindow?.isKeyWindow == true }

    // Set when a hotkey goes down, so the target cannot change mid-gesture.
    private var pid: pid_t = 0
    private var target: AXUIElement?
    private var screen = NSScreen.main ?? NSScreen.screens[0]
    private var session = 0
    private var padding: CGFloat { CGFloat(settings.padding) }
    private var visible = false // whether the overlay is showing
    private var mode = Mode.windows
    private var dot = CGPoint.zero

    private var entries: [Entry]? // the cards on show
    private var shown = "" // the id of the source they came from
    private var selected = 0
    private var pair: Entry? // marked to go side by side with the next pick
    private var pictures: [CGWindowID: CGImage] = [:] // kept only while the key is down
    private var loading = false // the next cards are on their way
    private var early = 0 // steps made before they arrived
    private var asked = Set<CGWindowID>() // pictures already requested
    private var request = 0 // only the newest request may show its cards
    private let scripts = DispatchQueue(label: "padsnap.plugins", qos: .userInitiated, attributes: .concurrent)
    private var placements = 0 // counts windows placed by hand
    private var wantedPreviews = false
    private var undo: [(window: AXUIElement, frame: CGRect)] = [] { didSet { settle(undo.map(\.window)) } }
    /// Windows the user has placed or picked. Their size is the user's choice, so a pick never fills the screen with them.
    private var settled = Set<CGWindowID>()

    private let sound = DispatchQueue(label: "padsnap.levels", qos: .userInteractive)
    private var levels: [Control: Double] = [:], muted = false
    private var before: (levels: [Control: Double], muted: Bool) = ([:], false) // for Esc
    private var writing = Set<Control>()

    private enum Side { case apps, plugins }
    private var deckSide = Side.apps, deckPage = 0

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.split.3x3", accessibilityDescription: "Padsnap")
        let menu = NSMenu()
        toggle = menu.addItem(withTitle: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self; toggle.state = .on
        menu.addItem(withTitle: "Settings\u{2026}", action: #selector(openSettings), keyEquivalent: ",").target = self
        if let updater = Updates.controller {
            menu.addItem(withTitle: "Check for Updates\u{2026}", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "").target = updater
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Padsnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        settings.changed = { [weak self] in
            // Published values change after this call, so read them in the next turn.
            DispatchQueue.main.async { self?.useSettings() }
        }
        useSettings()
        if !settings.isSetUp { openSetup() } else {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        waitForAccess()
    }

    private func useSettings() {
        Input.shared.setGrid(settings.grid)
        Input.shared.setHotkeys(settings.modes, hand: settings.hand)
        if settings.previews && !previewsWereOn && !Previews.allowed { askForPreviews() }
        previewsWereOn = settings.previews
    }
    private lazy var previewsWereOn = settings.previews

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView { [weak self] in self?.openSetup(hand: $0) }))
            w.title = "Padsnap Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func openSetup(hand: Hand? = nil) {
        let setup = Setup()
        if settings.isSetUp { setup.step = .hand }
        if let hand { setup.hand = hand; setup.step = .hotkeys }
        self.setup = setup
        let view = SetupView(setup: setup, allowPreviews: { [weak self] in self?.askForPreviews() }) { [weak self] in
            self?.settings.isSetUp = true
            self?.setupWindow?.close()
        }
        if setupWindow == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
            w.title = "Set Up Padsnap"
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            setupWindow = w
        }
        let isNew = setupWindow?.isVisible == false
        setupWindow?.contentViewController = NSHostingController(rootView: view)
        if isNew { setupWindow?.center() }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    /// Opening Padsnap again while it runs is the way in when the menu bar is full.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if settings.isSetUp { openSettings() } else if setupWindow?.isVisible != true { openSetup() }
        return false
    }

    private func waitForAccess() {
        guard AXIsProcessTrusted() else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.waitForAccess() }
            return
        }
        Input.shared.onUpdate = { [weak self] effects, dot, lean in
            guard let self else { return }
            if let dot { self.dot = dot }
            effects.forEach { self.apply($0) }
            if let dot { self.overlay.moveDot(to: dot) }
            if let lean, self.entries != nil, !self.loading { self.overlay.lean(lean) }
        }
        guard Input.shared.start() else {
            let alert = NSAlert()
            alert.messageText = "Padsnap could not read the trackpad"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // The first look at an app's icon is slow, so do it before the deck opens.
        let ids = settings.deckApps.ids
        ax.async { ids.compactMap(InstalledApp.init(id:)).forEach { _ = $0.icon } }
        log.notice("ready, previews \(Previews.allowed, privacy: .public)")
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            // A live event tap without Accessibility access can block clicks system-wide, so quit at once.
            if !AXIsProcessTrusted() { Input.shared.stop(); exit(1) }
            Input.shared.endIfKeyReleased()
        }
    }

    @objc private func toggleEnabled() {
        toggle.state = toggle.state == .on ? .off : .on
        Input.shared.setEnabled(toggle.state == .on)
    }

    private func askForPreviews() {
        // macOS shows its own prompt only once, so later clicks open the settings page.
        if UserDefaults.standard.bool(forKey: "askedForPreviews") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        } else {
            UserDefaults.standard.set(true, forKey: "askedForPreviews")
            CGRequestScreenCaptureAccess()
        }
    }

    private func apply(_ effect: Effect) {
        switch effect {
        case .ready(let continuing): if !continuing { getReady() }
        case .begin(let mode): begin(mode)
        case .preview(let s): overlay.highlight(s, dot: dot); tick()
        case .clearPreview: overlay.clearHighlight()
        case .openList(let list): show(list == .apps ? AppsSource() : WindowsSource())
        case .step(let d):
            if loading { early += d } else { step(d) }
        case .snap(let s): snap(s)
        case .choose: pick(keyIsDown: false)
        case .pick: pick(keyIsDown: true)
        case .mark: mark()
        case .hover(let i): overlay.hover(i); tick()
        case .launch(let i, let keysDown): launch(i, keysDown)
        case .page(let d): turnPage(by: d)
        case .side(let d): turnSide(d)
        case .peek(let i): peek(i)
        case .adjust(let c, let d): adjust(c, d)
        case .mute:
            muted.toggle(); tick()
            overlay.setControl(.volume, levels[.volume], muted: muted)
            let on = muted
            sound.async { Levels.isMuted = on }
        case .revert: revert()
        case .tidy: tidy()
        case .undo:
            tick()
            if practicing { return }
            let old = undo
            undo = []
            ax.async { old.forEach { Windows.setFrame($0.window, $0.frame) } }
        case .close: close()
        case .hide:
            close()
            session += 1; pair = nil; pictures = [:]; asked = []
            if wantedPreviews && !Previews.allowed && !UserDefaults.standard.bool(forKey: "askedForPreviews") { askForPreviews() }
        }
    }

    /// A hotkey went down. Nothing shows until the pad is touched, but the window is looked up now, so it is ready in time.
    private func getReady() {
        session += 1
        entries = nil; pair = nil; loading = false; pictures = [:]; asked = []
        screen = NSScreen.main ?? NSScreen.screens[0]
        aim(at: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)
    }

    private func begin(_ mode: Mode) {
        self.mode = mode
        visible = true
        Cursor.hide()
        overlay.begin(on: screen, grid: settings.grid, padding: padding, pad: mode == .windows)
        switch mode {
        case .windows, .switcher: break // the gestures say what to show
        case .launcher: deckSide = .apps; deckPage = 0; showDeck()
        case .controls: showControls()
        case .cards: if let f = settings.features.first(where: { $0.mode == mode }) { showPlugin(f) }
        }
    }

    /// Hides everything. The keys may still be down.
    private func close() {
        request += 1; loading = false
        entries = nil
        guard visible else { return }
        visible = false
        overlay.end()
        let drift = Cursor.show(), slowest = Input.shared.takeSlowest()
        log.notice("closed: cursor drift \(drift, privacy: .public) pt, slowest event \(slowest, privacy: .public) ms")
    }

    /// Makes an app the subject of the next gestures. `picking` brings it to the front, off the main thread,
    /// and then its window fills the screen unless it is already in the layout.
    private func aim(at pid: pid_t, window: AXUIElement? = nil, picking: (() -> Void)? = nil) {
        let before = target, padding = padding, placements = placements
        self.pid = pid
        target = window
        let current = session
        ax.async {
            picking?()
            let w = window ?? Windows.focused(pid: pid)
            let frame = w.flatMap(Windows.frame)
            let id = w.flatMap(Windows.id)
            DispatchQueue.main.async {
                // Picking the window you are already in changes nothing.
                if picking != nil, self.placements == placements, let w, let frame, before.map({ !CFEqual($0, w) }) ?? true, let s = Self.screen(for: frame),
                   id.map({ self.settled.insert($0).inserted }) ?? true {
                    let area = Self.flip(s.visibleFrame)
                    if !Span.isTile(frame, in: area, padding: padding) {
                        self.ax.async {
                            let filled = Windows.fill(w, area.insetBy(dx: padding, dy: padding))
                            log.notice("picked \(NSStringFromRect(frame), privacy: .public) filled \(filled, privacy: .public)")
                            if filled { DispatchQueue.main.async { self.undo = [(w, frame)] } }
                        }
                    } else { log.notice("picked \(NSStringFromRect(frame), privacy: .public) already in place") }
                }
                guard self.session == current, self.pid == pid else { return }
                self.target = w
                if let frame, let s = Self.screen(for: frame), s != self.screen {
                    self.screen = s
                    if self.visible { self.overlay.begin(on: s, grid: self.settings.grid, padding: self.padding, pad: self.mode == .windows) }
                }
            }
        }
    }

    // MARK: Cards

    private var deck: Deck { deckSide == .apps ? settings.deckApps : settings.deckPlugins }

    private func showDeck(_ turn: Overlay.Turn = .none) {
        let open = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        let squares = (0..<Deck.size).map { i -> Overlay.Square? in
            guard let id = deck[deckPage * Deck.size + i] else { return nil }
            if deckSide == .plugins { return settings.features.first { $0.id == id }.map { .init(name: $0.name, icon: $0.icon) } }
            return InstalledApp(id: id).map { .init(name: $0.name, icon: $0.icon, isOpen: open.contains(id)) }
        }
        overlay.showDeck(squares, sides: ["Apps", "Plugins"], side: deckSide == .apps ? 0 : 1, page: deckPage, of: deck.pages, turn: turn)
    }

    private func turnPage(by d: Int) {
        let new = min(deck.pages - 1, max(0, deckPage + d))
        guard new != deckPage else { overlay.hover(nil); return }
        deckPage = new
        tick()
        showDeck(d > 0 ? .next : .previous)
    }

    private func turnSide(_ d: Int) {
        let new: Side = d > 0 ? .plugins : .apps
        guard new != deckSide else { overlay.hover(nil); return }
        deckSide = new; deckPage = 0
        tick()
        showDeck(d > 0 ? .right : .left)
    }

    /// `keysDown` is false when letting go of the keys chose the square. A plugin needs them, so it only opens with a tap.
    private func launch(_ i: Int, _ keysDown: Bool) {
        guard let id = deck[deckPage * Deck.size + i] else { return }
        if deckSide == .plugins {
            if keysDown, let f = settings.features.first(where: { $0.id == id }) { enter(f) }
            return
        }
        guard let app = InstalledApp(id: id) else { NSSound.beep(); return }
        if practicing { setup?.opened = app.name; return }
        let running = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == id && $0.activationPolicy == .regular }
        if let running { aim(at: running.processIdentifier) { Windows.activate(running) } }
        // Also for an app that is open: it makes a window if there is none, as a click in the Dock does.
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { _, error in
            if let error { log.error("open \(id, privacy: .public): \(error.localizedDescription, privacy: .public)"); DispatchQueue.main.async { NSSound.beep() } }
        }
    }

    /// Shows the windows of the app in this square.
    private func peek(_ i: Int) {
        guard deckSide == .apps, let id = deck[deckPage * Deck.size + i], let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == id }) else { return }
        mode = .cards("windows")
        Input.shared.enter(mode)
        show(WindowsSource(), of: app.processIdentifier)
    }

    /// Opens a plugin from the deck.
    private func enter(_ f: Feature) {
        mode = f.mode
        Input.shared.enter(f.mode)
        request += 1; loading = false; entries = nil
        switch f.mode {
        case .windows: overlay.clearHighlight(); tick()
        case .switcher: show(AppsSource())
        case .controls: showControls()
        default: showPlugin(f)
        }
    }

    // MARK: Controls

    private func showControls() {
        muted = Levels.isMuted
        levels = [.brightness: Levels.get(.brightness), .volume: Levels.get(.volume)].compactMapValues { $0 }
        before = (levels, muted)
        overlay.showControls(brightness: levels[.brightness], volume: levels[.volume], muted: muted)
    }

    private func adjust(_ c: Control, _ d: Double) {
        guard let old = levels[c] else { return }
        let new = min(1, max(0, old + d))
        guard new != old else { return }
        if new == 0 || new == 1 { tick() } // the end of the range
        levels[c] = new
        if c == .volume && muted { muted = false; sound.async { Levels.isMuted = false } }
        overlay.setControl(c, new, muted: c == .volume && muted)
        write(c)
    }

    /// Setting the volume can take longer than a frame, so only the newest level is written.
    private func write(_ c: Control) {
        guard writing.insert(c).inserted else { return }
        DispatchQueue.main.async {
            self.writing.remove(c)
            guard let level = self.levels[c] else { return }
            self.sound.async { Levels.set(c, level) }
        }
    }

    private func revert() {
        levels = before.levels; muted = before.muted
        let (old, mute) = before
        sound.async { old.forEach { Levels.set($0.key, $0.value) }; Levels.isMuted = mute }
    }

    private func showPlugin(_ f: Feature) {
        if let p = f.plugin { show(PluginCards(plugin: p)) }
    }

    private func show(_ wanted: CardSource, of app: pid_t? = nil) {
        tick()
        let source = practicing ? PracticeCards(id: wanted.id) : wanted
        // From the app cards, the window cards belong to the app in front, even though it is not active yet.
        let front = app ?? entries.flatMap { $0.indices.contains(selected) ? $0[selected].pid : nil } ?? pid
        request += 1; loading = true; early = 0
        let current = session, request = request
        (source is PluginCards ? scripts : ax).async {
            let new = source.entries(for: front)
            DispatchQueue.main.async {
                guard self.session == current, self.request == request else { return }
                self.display(new, from: source.id, front: front)
            }
        }
    }

    private func display(_ new: [Entry], from id: String, front: pid_t = 0) {
        let into = shown == "apps" && id == "windows", back = shown == "windows" && id == "apps"
        let move: CardMove = entries == nil ? .fresh : into ? .into : back ? .back : .fresh
        // Going back lands on the app you came from.
        selected = new.firstIndex { move == .back ? $0.pid == front : $0.isCurrent } ?? 0
        entries = new.map { e in var e = e; e.card.picture = e.window.flatMap { pictures[$0] }; return e }
        shown = id
        overlay.showCards(entries!.map(\.card), selected: selected, move: move, sides: mode == .switcher ? ["Apps", "Windows"] : nil, side: id == "apps" ? 0 : 1)
        showPair()
        loading = false
        if early != 0 { step(early) }
        loadPictures(new.compactMap(\.window))
        loadWindowsAhead()
    }

    private func step(_ d: Int) {
        guard let entries, !entries.isEmpty else { return }
        let n = entries.count, next = ((selected + d) % n + n) % n // the cards are a loop
        guard next != selected else { return }
        selected = next
        overlay.select(next)
        tick()
        loadWindowsAhead()
    }

    /// Resting on an app gets its windows' pictures ready, so they are there when its card opens.
    private func loadWindowsAhead() {
        guard shown == "apps", showsPreviews, Previews.allowed, let entries, let app = entries[selected].pid else { return }
        let current = session
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            func resting() -> Bool { self.session == current && self.shown == "apps" && self.entries.map { $0.indices.contains(self.selected) && $0[self.selected].pid == app } == true }
            guard resting() else { return }
            self.ax.async {
                let ids = Windows.list(pid: app).prefix(12).compactMap { Windows.id($0.element) }
                DispatchQueue.main.async { if self.session == current { self.loadPictures(ids) } }
            }
        }
    }

    private var showsPreviews: Bool { settings.previews && !(settings.hidesPreviews && Previews.isScreenShared) }

    private func loadPictures(_ ids: [CGWindowID]) {
        let ids = ids.filter { !asked.contains($0) }, current = session
        guard !ids.isEmpty, showsPreviews else { return }
        wantedPreviews = true
        asked.formUnion(ids)
        Previews.load(ids) { id, image in
            guard self.session == current, self.showsPreviews else { return }
            self.pictures[id] = image
            if let i = self.entries?.firstIndex(where: { $0.window == id }) { self.overlay.setPreview(image, at: i) }
        }
    }

    private func pick(keyIsDown: Bool) {
        guard let entries, entries.indices.contains(selected) else { if keyIsDown { close() }; return }
        let entry = entries[selected]
        if keyIsDown { close() }
        if practicing { setup?.opened = entry.card.title; return }
        if let first = pair, entry.pid != nil, !same(first, entry) { pair = nil; sideBySide(first, entry); return }
        pair = nil
        switch entry.pick {
        case .window(let pid, let w): aim(at: pid, window: w) { Windows.focus(w, pid: pid) }
        case .app(let app): aim(at: app.processIdentifier) { Windows.activate(app) }
        case .item(let plugin, let id):
            let app = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            scripts.async {
                do { try plugin.pick(id, frontApp: app) } catch {
                    log.error("plugin \(plugin.manifest.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    DispatchQueue.main.async { NSSound.beep() }
                }
            }
        case .nothing: break
        }
    }

    // MARK: Side by side

    private func same(_ a: Entry, _ b: Entry) -> Bool {
        if let x = a.window, let y = b.window { return x == y }
        return a.pid == b.pid
    }

    private func mark() {
        guard let entries, entries.indices.contains(selected), entries[selected].pid != nil else { return }
        pair = pair.map { same($0, entries[selected]) } == true ? nil : entries[selected]
        showPair()
        tick()
    }

    private func showPair() {
        guard let pair else { overlay.mark(nil, label: "", note: nil); return }
        overlay.mark(entries?.firstIndex { same($0, pair) }, label: "Left", note: "\(pair.card.title) goes left. Choose the one for the right.")
    }

    private func sideBySide(_ left: Entry, _ right: Entry) {
        placements += 1
        let area = Self.flip(screen.visibleFrame), padding = padding, usable = area.insetBy(dx: padding, dy: padding)
        let current = session
        ax.async {
            var old: [(AXUIElement, CGRect)] = [], front: (pid_t, AXUIElement)?
            for (i, e) in [left, right].enumerated() {
                let pid = e.pid!
                var window: AXUIElement?
                if case .window(_, let w) = e.pick { window = w } else { window = Windows.focused(pid: pid) ?? Windows.list(pid: pid).first?.element }
                guard let w = window else { continue }
                Windows.focus(w, pid: pid)
                let was = Windows.frame(w), want = Span(cols: i...i, rows: 0...1, grid: 2).frame(in: area, padding: padding)
                if let was, Windows.place(w, want, on: usable) != nil { old.append((w, was)) }
                front = (pid, w)
            }
            log.notice("side by side: placed \(old.count, privacy: .public) of 2")
            DispatchQueue.main.async {
                if old.count < 2 { NSSound.beep() }
                self.undo = old
                if self.session == current, let front { (self.pid, self.target) = front }
            }
        }
    }

    private func settle(_ windows: [AXUIElement]) {
        ax.async {
            let ids = windows.compactMap(Windows.id)
            DispatchQueue.main.async { self.settled.formUnion(ids) }
        }
    }

    private func snap(_ span: Span) {
        if practicing {
            setup?.place = span; setup?.placed = true
            return
        }
        placements += 1 // a pick still in progress must not fill over this
        guard let w = target else { NSSound.beep(); return }
        let area = Self.flip(screen.visibleFrame), want = span.frame(in: area, padding: padding), usable = area.insetBy(dx: padding, dy: padding)
        ax.async {
            guard let old = Windows.frame(w), let got = Windows.place(w, want, on: usable) else {
                DispatchQueue.main.async { NSSound.beep() }
                return
            }
            log.notice("placed want \(NSStringFromRect(want), privacy: .public) got \(NSStringFromRect(got), privacy: .public)")
            DispatchQueue.main.async { self.undo = [(w, old)] }
        }
    }

    /// Gives every visible window on this screen exact padding, in the place closest to where it is.
    private func tidy() {
        if practicing { return }
        placements += 1
        let area = Self.flip(screen.visibleFrame), padding = padding, grid = settings.grid, usable = area.insetBy(dx: padding, dy: padding)
        tick()
        ax.async {
            let all = Windows.visible(on: area), want = Span.tidy(all.map(\.frame), in: area, padding: padding, grid: grid)
            let old = zip(all, want).compactMap { w, f in f.flatMap { Windows.place(w.window, $0, on: usable) == nil ? nil : (w.window, w.frame) } }
            log.notice("tidied \(old.count, privacy: .public) of \(all.count, privacy: .public) windows")
            if !old.isEmpty { DispatchQueue.main.async { self.undo = old } }
        }
    }

    private func tick() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }

    /// AppKit measures from the bottom left of the first screen; Accessibility from its top left.
    private static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: NSScreen.screens[0].frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    private static func screen(for window: CGRect) -> NSScreen? {
        func overlap(_ s: NSScreen) -> CGFloat { let i = flip(s.frame).intersection(window); return i.isNull ? 0 : i.width * i.height }
        return NSScreen.screens.max { overlap($0) < overlap($1) }
    }
}

// For people writing plugins: Padsnap.app/Contents/MacOS/padsnap --check <plugin folder>
if let i = CommandLine.arguments.firstIndex(of: "--check"), CommandLine.arguments.count > i + 1 {
    var report: String, ok = false
    do {
        let p = try Plugin(folder: URL(fileURLWithPath: CommandLine.arguments[i + 1])), items = try p.items(frontApp: nil)
        report = "\(p.manifest.name) works. It listed \(items.count) items.\n" + items.map { "  \($0.title)\($0.detail.map { " (\($0))" } ?? "")\n" }.joined()
        ok = true
    } catch { report = "Problem: \(error.localizedDescription)\n" }
    print(report, terminator: "")
    exit(ok ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()
