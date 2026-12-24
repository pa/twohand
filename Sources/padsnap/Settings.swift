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
    /// The hand on the keys.
    @Published private(set) var hand: Hand { didSet { saved.set(hand.rawValue, forKey: "hand") } }
    @Published var hotkeys: [String: Hotkey] { didSet { save(); changed() } }
    @Published private(set) var custom: [Feature] = []
    @Published private(set) var sources: [String: PluginSource] = [:]
    /// While a hotkey is being recorded, hotkeys must not open anything.
    @Published var recording: String? { didSet { Input.shared.setPaused(recording != nil) } }

    var features: [Feature] { Feature.builtIn + custom }
    var isSetUp: Bool {
        get { saved.bool(forKey: "isSetUp") }
        set { saved.set(newValue, forKey: "isSetUp") }
    }

    private init() {
        let n = saved.integer(forKey: "grid"), keys = saved.dictionary(forKey: "hotkeys")
        grid = (2...4).contains(n) ? n : 3
        padding = saved.object(forKey: "padding") as? Int ?? 8
        previews = saved.object(forKey: "previews") as? Bool ?? true
        let hand = Hand(rawValue: saved.string(forKey: "hand") ?? "") ?? .left
        self.hand = hand
        hotkeys = (keys ?? [:]).compactMapValues { v in
            let d = v as? [String: Int]
            let hotkey = Hotkey(Keys(rawValue: v as? Int ?? d?["modifiers"] ?? 0), key: d?["key"])
            return hotkey.problem(hand) == nil ? hotkey : nil
        }
        save()
        reloadPlugins()
    }

    private func save() {
        saved.set(hotkeys.mapValues { h -> Any in h.key.map { ["modifiers": h.modifiers.rawValue, "key": $0] } ?? h.modifiers.rawValue }, forKey: "hotkeys")
    }

    func reloadPlugins() {
        custom = PluginStore.standard.installed().map {
            Feature(id: $0.manifest.id, name: $0.manifest.name, symbol: $0.manifest.icon ?? "puzzlepiece.extension", mode: .cards($0.manifest.id), plugin: $0)
        }
        sources = PluginStore.standard.sources()
        changed()
    }

    func use(_ hand: Hand, _ hotkeys: [String: Hotkey]) { self.hand = hand; self.hotkeys = hotkeys }

    var modes: [Hotkey: Mode] {
        Dictionary(features.compactMap { f in hotkeys[f.id].map { ($0, f.mode) } }, uniquingKeysWith: { a, _ in a })
    }
}
