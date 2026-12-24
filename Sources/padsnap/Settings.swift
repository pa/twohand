import AppKit
import PadKit

/// A plugin as the user sees it: one of ours, or one they added.
struct Feature: Identifiable {
    let id, name, symbol: String
    let mode: Mode
    var plugin: Plugin?
    var icon: NSImage? { Card.symbol(symbol) }

    static let builtIn = [
        Feature(id: "windows", name: "Window Management", symbol: "rectangle.split.3x3", mode: .windows),
        Feature(id: "switcher", name: "Switcher", symbol: "square.stack.3d.down.right", mode: .switcher),
        Feature(id: "launcher", name: "Launcher", symbol: "square.grid.3x3", mode: .launcher),
    ]
}

/// Everything the user can change. Saved at once.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let saved = UserDefaults.standard
    /// Called after any change.
    var changed: () -> Void = {}

    @Published var grid: Int { didSet { saved.set(grid, forKey: "grid"); changed() } }
    @Published var padding: Int { didSet { saved.set(padding, forKey: "padding"); changed() } }
    @Published var previews: Bool { didSet { saved.set(previews, forKey: "previews"); changed() } }
    @Published private(set) var hotkeys: [String: Keys] { didSet { saved.set(hotkeys.mapValues(\.rawValue), forKey: "hotkeys"); changed() } }
    @Published private(set) var custom: [Feature] = []
    @Published private(set) var sources: [String: PluginSource] = [:]
    /// While a hotkey is being recorded, hotkeys must not open anything.
    @Published var recording: String? { didSet { Input.shared.setPaused(recording != nil) } }

    var features: [Feature] { Feature.builtIn + custom }
    let isFirstLaunch: Bool

    private init() {
        let n = saved.integer(forKey: "grid"), keys = saved.dictionary(forKey: "hotkeys") as? [String: Int]
        grid = (2...4).contains(n) ? n : 3
        padding = saved.object(forKey: "padding") as? Int ?? 8
        previews = saved.object(forKey: "previews") as? Bool ?? true
        hotkeys = (keys ?? [:]).mapValues(Keys.init(rawValue:))
        isFirstLaunch = keys == nil
        saved.set(hotkeys.mapValues(\.rawValue), forKey: "hotkeys")
        reloadPlugins()
    }

    func reloadPlugins() {
        custom = PluginStore.standard.installed().map {
            Feature(id: $0.manifest.id, name: $0.manifest.name, symbol: $0.manifest.icon ?? "puzzlepiece.extension", mode: .cards($0.manifest.id), plugin: $0)
        }
        sources = PluginStore.standard.sources()
        changed()
    }

    func owner(of keys: Keys) -> Feature? { features.first { hotkeys[$0.id] == keys } }

    /// Nil clears the hotkey. A hotkey opens one plugin, so anyone else who had it loses it.
    func setHotkey(_ keys: Keys?, for id: String) {
        var all = hotkeys
        if let keys { all = all.filter { $0.value != keys } }
        all[id] = keys
        hotkeys = all
    }

    var modes: [Keys: Mode] {
        Dictionary(features.compactMap { f in hotkeys[f.id].map { ($0, f.mode) } }, uniquingKeysWith: { a, _ in a })
    }
}
