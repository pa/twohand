import AppKit
import PadKit

/// Everything the user can change. Saved at once.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let saved = UserDefaults.standard
    /// Called after any change.
    var changed: () -> Void = {}

    @Published var grid: Int { didSet { saved.set(grid, forKey: "grid"); changed() } }
    @Published var padding: Int { didSet { saved.set(padding, forKey: "padding"); changed() } }
    @Published var previews: Bool { didSet { saved.set(previews, forKey: "previews"); changed() } }
    @Published var deckApps: Deck { didSet { saved.set(deckApps.ids, forKey: "deckApps") } }
    @Published var deckPlugins: Deck { didSet { saved.set(deckPlugins.ids, forKey: "places") } }
    /// No window pictures while the screen is shared or recorded.
    @Published var hidesPreviews: Bool { didSet { saved.set(hidesPreviews, forKey: "hidesPreviews") } }
    /// Plugins that work without showing anything on the screen.
    @Published var hidden: Set<String> { didSet { saved.set(hidden.sorted(), forKey: "hidden") } }
    /// The hand on the keys.
    @Published private(set) var hand: Hand { didSet { saved.set(hand.rawValue, forKey: "hand") } }
    @Published var hotkeys: [String: Hotkey] { didSet { save(); changed() } }
    /// While a hotkey is being recorded, hotkeys must not open anything.
    @Published var recording: String? { didSet { Input.shared.setPaused(recording != nil) } }

    var isSetUp: Bool {
        get { saved.bool(forKey: "isSetUp") }
        set { saved.set(newValue, forKey: "isSetUp") }
    }

    private init() {
        let n = saved.integer(forKey: "grid"), keys = saved.dictionary(forKey: "hotkeys")
        grid = (2...4).contains(n) ? n : 3
        padding = saved.object(forKey: "padding") as? Int ?? 8
        previews = saved.object(forKey: "previews") as? Bool ?? true
        deckApps = Deck(saved.stringArray(forKey: "deckApps") ?? InstalledApp.starters())
        // New plugins go to the first free square; ones that are gone leave a gap.
        let ids = Feature.all.filter { $0.mode != .launcher }.map(\.id)
        var plugins = Deck((saved.stringArray(forKey: "places") ?? []).map { ids.contains($0) ? $0 : "" })
        plugins.fill(ids)
        deckPlugins = plugins
        hidesPreviews = saved.object(forKey: "hidesPreviews") as? Bool ?? true
        hidden = Set(saved.stringArray(forKey: "hidden") ?? [])
        let hand = Hand(rawValue: saved.string(forKey: "hand") ?? "") ?? .left
        self.hand = hand
        hotkeys = (keys ?? [:]).filter { k, _ in Feature.all.contains { $0.id == k } }.compactMapValues { v in
            let d = v as? [String: Int]
            let hotkey = Hotkey(Keys(rawValue: v as? Int ?? d?["modifiers"] ?? 0), key: d?["key"])
            return hotkey.problem(hand) == nil ? hotkey : nil
        }
        save()
        saved.set(deckApps.ids, forKey: "deckApps") // so the starting page stays put too
        saved.set(deckPlugins.ids, forKey: "places")
    }

    private func save() {
        saved.set(hotkeys.mapValues { h -> Any in h.key.map { ["modifiers": h.modifiers.rawValue, "key": $0] } ?? h.modifiers.rawValue }, forKey: "hotkeys")
    }

    func use(_ hand: Hand, _ hotkeys: [String: Hotkey]) { self.hand = hand; self.hotkeys = hotkeys }

    var modes: [Hotkey: Mode] {
        Dictionary(Feature.all.compactMap { f in hotkeys[f.id].map { ($0, f.mode) } }, uniquingKeysWith: { a, _ in a })
    }
}
