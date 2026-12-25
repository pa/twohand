import AppKit
import Carbon
import PadKit
import SwiftUI

/// A small picture of the keyboard and trackpad, with the keys one hand can hold.
struct Keyboard: View {
    let hand: Hand
    private static let rows: [[(code: Int, width: CGFloat)]] = [
        [(53, 1.5)] + [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].map { ($0, 1) } + [(-1, 1)], // Touch ID
        [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24].map { ($0, 1) } + [(51, 1.5)],
        [(48, 1.5)] + [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42].map { ($0, 1) },
        [(57, 1.75)] + [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39].map { ($0, 1) } + [(36, 1.75)],
        [(56, 2.25)] + [6, 7, 8, 9, 11, 45, 46, 43, 47, 44].map { ($0, 1) } + [(60, 2.25)],
        [(63, 1), (59, 1), (58, 1), (55, 1.25), (49, 5), (54, 1.25), (61, 1), (123, 1), (125, 1), (124, 1)],
    ]
    private static let labels = [-1: "", 63: "fn", 59: "\u{2303}", 58: "\u{2325}", 61: "\u{2325}", 55: "\u{2318}", 54: "\u{2318}", 56: "\u{21E7}", 60: "\u{21E7}", 57: "\u{21EA}", 49: ""]
    private var base: Int { hand == .left ? 63 : 61 }
    private var reach: Set<Int> { Hotkey.reach(hand).subtracting([Hotkey.undoKey(hand)]).union(hand == .left ? [59, 58, 55, 56] : [54, 60]) }

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Self.rows.indices, id: \.self) { r in
                HStack(spacing: 3) {
                    ForEach(Self.rows[r].indices, id: \.self) { c in key(Self.rows[r][c].code, Self.rows[r][c].width) }
                }
            }
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary)
                .overlay { Image(systemName: "hand.point.up.left.fill").scaleEffect(x: hand == .left ? 1 : -1).foregroundStyle(.secondary) }
                .frame(width: 150, height: 62).padding(.top, 5)
        }
        .accessibilityElement().accessibilityLabel("Your \(hand.rawValue) hand holds the keys. Your \(hand.other.rawValue) hand uses the trackpad.")
    }

    private func key(_ code: Int, _ width: CGFloat) -> some View {
        let isBase = code == base, inReach = reach.contains(code)
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(isBase ? AnyShapeStyle(Color.accentColor) : inReach ? AnyShapeStyle(Color.accentColor.opacity(0.28)) : AnyShapeStyle(.quaternary))
            .overlay { Text(Self.labels[code] ?? Hotkey.name(of: code, typed: Self.typed(code))).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isBase ? AnyShapeStyle(.white) : inReach ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary)) }
            .frame(width: 26 * width + 3 * (width - 1), height: 22)
    }

    /// What a key types on the keyboard in use.
    static func typed(_ code: Int) -> String? {
        guard code >= 0, let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars)
        }
        return status == noErr && length > 0 ? String(utf16CodeUnits: chars, count: length) : nil
    }
}
