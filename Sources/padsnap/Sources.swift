import AppKit
import PadKit

/// Something that fills the cards. The switcher that comes with Padsnap uses this too, like any other plugin.
protocol CardSource {
    var id: String { get }
    /// May block, so call it off the main thread. Must return at least one entry.
    func entries(for pid: pid_t) -> [Entry]
}

struct Entry {
    enum Pick {
        case window(pid_t, AXUIElement)
        case app(NSRunningApplication)
        case item(Plugin, String)
        case open(Feature)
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

struct PluginCards: CardSource {
    let plugin: Plugin
    var id: String { plugin.manifest.id }
    var name: String { plugin.manifest.name }
    var icon: NSImage? { Card.symbol(plugin.manifest.icon) }
    func entries(for pid: pid_t) -> [Entry] {
        do {
            let items = try plugin.items(frontApp: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
            if items.isEmpty { return [Entry(Card(title: "Nothing here", detail: name, icon: icon), .nothing)] }
            return items.map { item in
                let file = item.image.map { plugin.folder.appendingPathComponent($0).resolvingSymlinksInPath() }
                let image = file.flatMap { $0.path.hasPrefix(plugin.folder.path + "/") ? NSImage(contentsOf: $0) : nil }
                return Entry(Card(title: item.title, detail: item.detail ?? "", icon: image ?? Card.symbol(item.symbol ?? plugin.manifest.icon)), .item(plugin, item.id))
            }
        } catch {
            return [Entry(Card(title: "\(name) did not work", detail: error.localizedDescription, icon: Card.symbol("exclamationmark.triangle")), .nothing)]
        }
    }
}

/// Every plugin, most recently used first.
struct AllFeatures: CardSource {
    let id = "more"
    let all: [Feature]
    func entries(for pid: pid_t) -> [Entry] {
        let used = UserDefaults.standard.dictionary(forKey: "used") as? [String: Double] ?? [:]
        return all.enumerated().sorted { (used[$0.element.id] ?? 0, -$0.offset) > (used[$1.element.id] ?? 0, -$1.offset) }
            .map { Entry(Card(title: $0.element.name, detail: "Tap to open", icon: $0.element.icon), .open($0.element)) }
    }
}
