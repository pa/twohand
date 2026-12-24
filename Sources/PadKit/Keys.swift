/// The modifier keys that can open a plugin.
public struct Keys: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let fn = Keys(rawValue: 1), control = Keys(rawValue: 2), option = Keys(rawValue: 4)
    public static let shift = Keys(rawValue: 8), command = Keys(rawValue: 16)

    /// One key alone gets in the way of typing and clicking, except Fn.
    public var isUsable: Bool { self == .fn || rawValue.nonzeroBitCount > 1 }

    public var text: String {
        [(Keys.fn, "fn"), (.control, "\u{2303}"), (.option, "\u{2325}"), (.shift, "\u{21E7}"), (.command, "\u{2318}")]
            .filter { contains($0.0) }.map(\.1).joined(separator: " ")
    }
}

/// What a hotkey opens.
public enum Mode: Hashable, Sendable {
    case windows, switcher, launcher
    case cards(String) // a plugin, by id
}
