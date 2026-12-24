import Foundation

/// The hand on the keys. The other one is on the trackpad.
public enum Hand: String, CaseIterable, Sendable {
    case left, right
    public var other: Hand { self == .left ? .right : .left }
}

/// Modifier keys.
public struct Keys: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// `fn` is the key every hotkey starts with. Apple keyboards have it on the left only, so for the right hand it means right Option.
    public static let fn = Keys(rawValue: 1), control = Keys(rawValue: 2), option = Keys(rawValue: 4)
    public static let shift = Keys(rawValue: 8), command = Keys(rawValue: 16)

    /// From the flags of a CGEvent or an NSEvent, which use the same bits.
    public init(flags f: UInt64, hand: Hand) {
        self = []
        let leftOption: UInt64 = 0x20, rightOption: UInt64 = 0x40
        if f & (hand == .left ? 0x800000 : rightOption) != 0 { insert(.fn) }
        if f & (hand == .left ? 0x80000 : leftOption) != 0 { insert(.option) }
        if f & 0x40000 != 0 { insert(.control) }
        if f & 0x20000 != 0 { insert(.shift) }
        if f & 0x100000 != 0 { insert(.command) }
    }

    /// The key codes of each modifier.
    public static func codes(for hand: Hand) -> [(key: Keys, codes: [Int])] {
        [(.fn, hand == .left ? [63] : [61]), (.option, hand == .left ? [58, 61] : [58]), (.control, [59, 62]), (.shift, [56, 60]), (.command, [55, 54])]
    }

    public func text(_ hand: Hand) -> String {
        [(Keys.fn, hand == .left ? "fn" : "right \u{2325}"), (.control, "\u{2303}"), (.option, "\u{2325}"), (.shift, "\u{21E7}"), (.command, "\u{2318}")]
            .filter { contains($0.0) }.map(\.1).joined(separator: " ")
    }
}

/// What to hold to open a plugin: Fn, alone or with other keys that the same hand can reach.
public struct Hotkey: Hashable, Sendable {
    public let modifiers: Keys
    public let key: Int? // key code
    public init(_ modifiers: Keys, key: Int? = nil) { self.modifiers = modifiers; self.key = key }

    /// `name` gives what a key types on this keyboard.
    public func text(_ hand: Hand, name: (Int) -> String?) -> String {
        [modifiers.text(hand), key.map { Self.name(of: $0, typed: name($0)) } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Why this hotkey cannot be used, or nil if it is fine.
    public func problem(_ hand: Hand) -> String? {
        if !modifiers.contains(.fn) { return "Hotkeys start with \(Keys.fn.text(hand)). Hold it, and add another key if you like." }
        guard let key else { return nil }
        if key == Self.undoKey(hand) { return "Padsnap uses this key for Undo." }
        return Self.reach(hand).contains(key) ? nil : "This key is hard to hold with your \(hand.rawValue) hand while the other one is on the trackpad."
    }

    /// What macOS does with these keys. Padsnap would take them over.
    public func macOSUse(_ hand: Hand) -> String? {
        guard hand == .left, modifiers == .fn, let key else { return nil }
        return [0: "show the Dock", 8: "open Control Center", 2: "start Dictation", 14: "open the emoji picker", 3: "make a window full screen", 12: "start a Quick Note"][key]
    }

    /// The same place under the other hand.
    public func mirrored(to hand: Hand) -> Hotkey {
        var m = modifiers.intersection([.fn, .shift])
        // There is no right Control on a MacBook, and right Option is taken.
        if modifiers != m { m.insert(hand == .right ? .command : .control) }
        let to = hand == .right ? Self.pairs : Dictionary(uniqueKeysWithValues: Self.pairs.map { ($1, $0) })
        return Hotkey(m, key: key.map { to[$0] ?? $0 })
    }

    public static func undoKey(_ hand: Hand) -> Int { hand == .left ? 6 : 44 } // Z, and / in the same place on the right

    public static func reach(_ hand: Hand) -> Set<Int> {
        hand == .left ? Set(pairs.keys).union([49]) : Set(pairs.values).union([49, 51, 123, 124, 125, 126, 39])
    }

    /// Key codes of the left hand's keys, and the ones in the same place for the right hand.
    private static let pairs = [18: 29, 19: 25, 20: 28, 21: 26, 23: 22, 48: 42, 12: 35, 13: 31, 14: 34, 15: 32, 17: 16,
                                0: 41, 1: 37, 2: 40, 3: 38, 5: 4, 6: 44, 7: 47, 8: 43, 9: 46, 11: 45,
                                122: 111, 120: 103, 99: 109, 118: 101, 96: 100]

    private static let names = [122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
                                49: "Space", 36: "\u{21A9}", 48: "\u{21E5}", 51: "\u{232B}", 53: "esc", 123: "\u{2190}", 124: "\u{2192}", 125: "\u{2193}", 126: "\u{2191}"]

    public static func name(of key: Int, typed: String?) -> String {
        names[key] ?? typed.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0.uppercased() } ?? "Key \(key)"
    }
}

/// What a hotkey opens.
public enum Mode: Hashable, Sendable {
    case windows, switcher, launcher
    case cards(String) // a plugin, by id
}
