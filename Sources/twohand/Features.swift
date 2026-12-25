import AppKit
import PadKit
import SwiftUI

/// A plugin that comes with Twohand. Everything Settings, Setup and the deck need to know about it is here;
/// `App.begin` shows it and `GestureMachine` reads its gestures.
struct Feature: Identifiable {
    let id, name, symbol, help: String
    let mode: Mode
    /// For the left hand. Offered next to an empty hotkey; nothing is set until the user accepts it.
    let suggestion: Hotkey
    /// Shown under the plugin in Settings. Made when asked for, because the views read `Settings`, which reads this list.
    let options: () -> AnyView

    var icon: NSImage? { Card.symbol(symbol) }
    func suggestion(for hand: Hand) -> Hotkey { hand == .left ? suggestion : suggestion.mirrored(to: .right) }

    static let all = [
        Feature(id: "windows", name: "Window Management", symbol: "rectangle.split.3x3",
                help: "Touch a spot to place the window. Swipe two fingers for halves, corners or the whole screen. Tap with two to tidy.",
                mode: .windows, suggestion: Hotkey([.fn, .control]), options: { AnyView(WindowOptions()) }),
        Feature(id: "switcher", name: "Switcher", symbol: "square.stack.3d.down.right",
                help: "Slide on the left half for apps, on the right half for windows. The middle does nothing.",
                mode: .switcher, suggestion: Hotkey(.fn), options: { AnyView(SwitcherOptions()) }),
        Feature(id: "launcher", name: "Deck", symbol: "square.grid.3x3",
                help: "Your apps and plugins, always in the same place. Touch one and let go of the keys, or tap several in a row. Swipe two fingers up or down for more pages, sideways for plugins.",
                mode: .launcher, suggestion: Hotkey([.fn, .shift]), options: { AnyView(DeckOptions()) }),
    ]
}

private struct WindowOptions: View {
    @ObservedObject var settings = Settings.shared
    var body: some View {
        Picker("Grid", selection: $settings.grid) { ForEach(2...4, id: \.self) { Text("\($0) x \($0)") } }
        Picker("Padding", selection: $settings.padding) { ForEach([0, 4, 8, 12, 16, 24], id: \.self) { Text($0 == 0 ? "None" : "\($0) px") } }
    }
}

private struct SwitcherOptions: View {
    @ObservedObject var settings = Settings.shared
    var body: some View {
        Toggle("Show window previews", isOn: $settings.previews)
        Toggle(isOn: $settings.hidesPreviews) {
            Text("Hide previews while sharing the screen")
            Text("Cards show app icons instead while an app shares or records your screen.")
        }.disabled(!settings.previews)
    }
}

private struct DeckOptions: View {
    var body: some View {
        VStack(spacing: 10) {
            DeckEditor()
            Text("Click a square to choose an app. Drag a square to move it.").font(.callout).foregroundStyle(.secondary)
        }
    }
}
