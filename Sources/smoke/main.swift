// Checks the Accessibility calls against real windows, opened by a second copy of this program.
// The copy matters: Accessibility calls to one's own process run off the main thread and can deadlock.
import AppKit
import PadKit

if CommandLine.arguments.contains("--windows") {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let windows = ["Smoke A", "Smoke B", "Smoke C"].enumerated().map { i, title in
        let w = NSWindow(contentRect: NSRect(x: 200 + i * 40, y: 300, width: 750, height: 550),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = title; w.isReleasedWhenClosed = false; w.makeKeyAndOrderFront(nil)
        if title == "Smoke C" { w.maxSize = NSSize(width: 800, height: 600) }
        if title == "Smoke B" { w.minSize = NSSize(width: 700, height: 500) }
        return w
    }
    withExtendedLifetime(windows) { app.run() }
}

setvbuf(stdout, nil, _IOLBF, 0)

if CommandLine.arguments.contains("--overlay") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let o = Overlay(), screen = NSScreen.screens[0]
    var steps: [(String, () -> Void)] = [
        ("idle", { o.begin(on: screen, grid: 3, padding: 8) }),
        ("two", { o.highlight(Span(cols: 0...1, rows: 0...1, grid: 3), dot: CGPoint(x: 0.5, y: 0.5)) }),
    ]
    // Real windows, so this also checks the pictures.
    let apps = Windows.apps()
    var pictures: [CGWindowID: CGImage] = [:]
    func cards() -> [Card] { apps.map { Card(title: $0.app.localizedName ?? "", detail: "", icon: $0.app.icon, picture: $0.window.flatMap { pictures[$0] }) } }
    let front = min(2, apps.count - 1)
    Previews.load(apps.compactMap(\.window)) { id, image in pictures[id] = image }
    steps.append(("launcher", {
let apps = ["Finder", "Safari", "Mail"].map { Overlay.Square(name: $0, icon: Card.symbol("app"), isOpen: $0 == "Finder") as Overlay.Square? }
        o.showDeck(apps, sides: ["Apps", "Plugins"], side: 0, page: 0, of: 2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { o.showDeck([Overlay.Square(name: "Notes", icon: Card.symbol("note"))], sides: ["Apps", "Plugins"], side: 0, page: 1, of: 2, turn: .next) }
        o.hover(2)
    }))
    steps.append(("cards", { o.showCards(cards()) }))
    for x in [0.15, 0.3, 0.45, 0.55] { steps.append(("lean \(x)", { o.lean(x) })) }
    steps.append(("wrap", { o.select(apps.count - 1) }))
    steps.append(("third", { o.select(front) }))
    steps.append(("into", {
        let c = cards()[front], others = cards().filter { $0.title != c.title }.prefix(3)
        o.showCards([c] + others.map { Card(title: "Window of \(c.title)", detail: c.title, icon: c.icon, picture: $0.picture) }, move: .into)
    }))
    steps.append(("mark", { o.select(1); o.mark(1, label: "Left", note: "This one goes left. Choose the one for the right.") }))
    steps.append(("back", { o.showCards(cards(), selected: front, move: .back) }))
    steps.append(("symbols", { o.showCards((0..<4).map { Card(title: "agent-\($0)", detail: "Waiting", icon: Card.symbol(["hand.raised", "gearshape.2", "moon", "bad.name"][$0])) }) }))
    steps.append(("end", { o.end() }))
    for (i, step) in steps.enumerated() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.0) { step.1(); print("\(step.0) \(o.windowNumber)") }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(steps.count) * 1.0) { print("visible=\(o.isVisible)"); exit(0) }
    app.run()
}

var failed = false
func check(_ name: String, _ ok: Bool, _ detail: Any = "") { print(ok ? "PASS" : "FAIL", name, detail); if !ok { failed = true } }

let child = Process()
child.executableURL = Bundle.main.executableURL
child.arguments = ["--windows"]
try child.run()
let pid = child.processIdentifier
Thread.sleep(forTimeInterval: 2)

let s = NSScreen.screens[0]
let screen = CGRect(x: s.visibleFrame.minX, y: s.frame.maxY - s.visibleFrame.maxY, width: s.visibleFrame.width, height: s.visibleFrame.height)
let list = Windows.list(pid: pid)
check("window ids", Set(list.compactMap { Windows.id($0.element) }).count == 3)
check("apps include the test app", Windows.apps().contains { $0.app.processIdentifier == pid && $0.window != nil })
check("list titles", Set(list.map(\.title)) == ["Smoke A", "Smoke B", "Smoke C"], list.map(\.title))
if let a = list.first(where: { $0.title == "Smoke A" })?.element, let b = list.first(where: { $0.title == "Smoke B" })?.element,
   let old = Windows.frame(a) {
    for grid in 2...4 { for row in 0..<grid { for col in 0..<grid {
        for span in [Span(cols: col...col, rows: row...row, grid: grid), Span(cols: 0...col, rows: 0...row, grid: grid)] {
            let want = span.frame(in: screen, padding: 8), got = Windows.place(a, want, on: screen) ?? .zero
            let off = max(abs(got.minX - want.minX), abs(got.minY - want.minY), abs(got.width - want.width), abs(got.height - want.height))
            if off > 1 { check("place \(span)", false, got) }
        }
    } } }
    check("place all grids", !failed)
    let small = Windows.place(b, Span(cols: 2...2, rows: 2...2, grid: 3).frame(in: screen), on: screen) ?? .zero
    check("too-small cell stays on screen", small.width >= 699 && screen.insetBy(dx: -1, dy: -1).contains(small), small)
    Windows.setFrame(a, old)
    check("undo", Windows.frame(a) == old)
    let full = screen.insetBy(dx: 8, dy: 8)
    check("a picked window fills the screen", Windows.fill(a, full) && Windows.frame(a) == full, Windows.frame(a) as Any)
    if let c = list.first(where: { $0.title == "Smoke C" })?.element, let was = Windows.frame(c) {
        check("a window that cannot grow is left alone", !Windows.fill(c, full) && Windows.frame(c) == was, Windows.frame(c) as Any)
    }
    /// Someone using the Mac meanwhile can bring another app forward.
    func inFront() -> String {
        let idle = [CGEventType.leftMouseDown, .keyDown].map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!
        return "\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing") is in front; last click or key \(idle) s ago"
    }
    let half = { Span(cols: $0...$0, rows: 0...1, grid: 2).frame(in: screen, padding: 8) }
    Windows.setFrame(b, half(1)); Windows.setFrame(a, half(0)); Windows.focus(b, pid: pid); Thread.sleep(forTimeInterval: 0.5); Windows.focus(a, pid: pid); Thread.sleep(forTimeInterval: 0.5)
    RunLoop.main.run(until: Date() + 0.1)
    check("picking a window brings its app forward", NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, inFront())
    check("a placed half is in place", Windows.frame(a).map { Span.isTile($0, in: screen, padding: 8) } == true, Windows.frame(a) as Any)
    AXUIElementSetAttributeValue(b, kAXMinimizedAttribute as CFString, kCFBooleanTrue); Thread.sleep(forTimeInterval: 1)
    Windows.focus(b, pid: pid)
    let filled = Windows.fill(b, full); Thread.sleep(forTimeInterval: 1)
    check("a minimized window opens and fills", filled && Windows.frame(b) == full, Windows.frame(b) as Any)
    // Switching apps, then asking for the new app's windows, is what happens when Fn stays down.
    let before = NSWorkspace.shared.frontmostApplication
    if let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) {
        Windows.activate(finder); RunLoop.main.run(until: Date() + 0.7)
        check("switch away", NSWorkspace.shared.frontmostApplication?.processIdentifier == finder.processIdentifier, inFront())
    }
    Windows.activate(NSRunningApplication(processIdentifier: pid)!)
    check("new app's window is known at once", Windows.focused(pid: pid).flatMap(Windows.id) != nil)
    RunLoop.main.run(until: Date() + 0.7)
    check("switch app", NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, inFront())
    Cursor.hide()
    let at = CGEvent(source: nil)!.location
    CGWarpMouseCursorPosition(CGPoint(x: at.x + 60, y: at.y + 60))
    let drift = Cursor.show(), back = CGEvent(source: nil)!.location
    check("cursor returns to where it was", drift > 50 && hypot(back.x - at.x, back.y - at.y) < 1.5, "drift \(drift) from \(at) back \(back)")
    Windows.focus(a, pid: pid)
    Thread.sleep(forTimeInterval: 0.5)
    check("focus", Windows.list(pid: pid).first?.title == "Smoke A")
    if let before { Windows.activate(before) }
} else { check("windows found", false) }
// macOS drops fractions of a point when it moves the cursor, hence the 1.5 above.
child.terminate()
exit(failed ? 1 : 0)
