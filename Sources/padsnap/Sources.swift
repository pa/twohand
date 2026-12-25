import AppKit
import PadKit

/// Something that fills the cards.
protocol CardSource {
    var id: String { get }
    /// May block, so call it off the main thread. Must return at least one entry.
    func entries(for pid: pid_t) -> [Entry]
}

struct Entry {
    enum Pick {
        case window(pid_t, AXUIElement)
        case app(NSRunningApplication)
        case nothing
    }
    var card: Card
    var window: CGWindowID?
    var isCurrent = false // where the row starts
    let pick: Pick
    init(_ card: Card, window: CGWindowID? = nil, _ pick: Pick) { self.card = card; self.window = window; self.pick = pick }

    var pid: pid_t? {
        switch pick {
        case .window(let pid, _): return pid
        case .app(let app): return app.processIdentifier
        default: return nil
        }
    }
}

struct AppsSource: CardSource {
    let id = "apps"
    func entries(for pid: pid_t) -> [Entry] {
        Windows.apps().map { app, window in Entry(Card(title: app.localizedName ?? "App", detail: "", icon: app.icon), window: window, .app(app)) }
    }
}

struct WindowsSource: CardSource {
    let id = "windows"
    func entries(for pid: pid_t) -> [Entry] {
        let app = NSRunningApplication(processIdentifier: pid), name = app?.localizedName ?? "App"
        var all = Windows.list(pid: pid).map { w in
            Entry(Card(title: w.title, detail: name, icon: app?.icon), window: Windows.id(w.element), .window(pid, w.element))
        }
        // The front window comes first. Start on it, but keep every window in a fixed place: oldest to newest.
        if !all.isEmpty { all[0].isCurrent = true }
        all.sort { ($0.window ?? 0) < ($1.window ?? 0) }
        guard all.isEmpty else { return all }
        return [Entry(Card(title: name, detail: "No open windows", icon: app?.icon), app.map { .app($0) } ?? .nothing)]
    }
}
