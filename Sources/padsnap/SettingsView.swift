import PadKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    /// Opens the setup window, for another hand if one is given.
    let setUp: (Hand?) -> Void

    var body: some View {
        Form {
            Section {
                Picker("Trackpad hand", selection: Binding(get: { settings.hand.other }, set: { setUp($0.other) })) {
                    Text("Left").tag(Hand.left); Text("Right").tag(Hand.right)
                }.pickerStyle(.segmented)
                LabeledContent("Hotkeys and practice") { Button("Set Up Again\u{2026}") { setUp(nil) } }
            }
            Section {
                ForEach(Feature.builtIn) { f in
                    PluginRow(feature: f, detail: Self.help[f.id] ?? "")
                    Group { options(f.id) }
                        .padding(.leading, PluginRow.indent) // under the plugin's name
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + PluginRow.indent }
                }
            } header: { Text("Built-in") } footer: {
                Text("Press a plugin's hotkey and touch the trackpad to use it. Only \(Keys.fn.text(settings.hand)) has to stay down. Let go to confirm, or press Esc to cancel. \(Hotkey.name(of: Hotkey.undoKey(settings.hand), typed: Keyboard.typed(Hotkey.undoKey(settings.hand)))) undoes the last window change.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            }
            if Updates.controller != nil {
                Section("Updates") { Toggle("Install updates automatically", isOn: Binding(get: { Updates.automatic }, set: { Updates.automatic = $0 })) }
            }
            Section("Custom") {
                if settings.custom.isEmpty { Text("Plugins you add appear here.").foregroundStyle(.secondary) }
                ForEach(settings.custom) { f in
                    PluginRow(feature: f, detail: settings.sources[f.id].map { s in s.commit.map { "\(s.url) at \($0.prefix(7))" } ?? "Linked to \(s.url)" } ?? "")
                }
                HStack {
                    Spacer()
                    Button("Add from Folder\u{2026}") { PluginActions.addFromFolder() }
                    Button("Add from Git\u{2026}") { PluginActions.addFromGit() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 580, height: 720)
    }

    @ViewBuilder private func options(_ id: String) -> some View {
        switch id {
        case "windows":
            Picker("Grid", selection: $settings.grid) { ForEach(2...4, id: \.self) { Text("\($0) x \($0)") } }
            Picker("Padding", selection: $settings.padding) { ForEach([0, 4, 8, 12, 16, 24], id: \.self) { Text($0 == 0 ? "None" : "\($0) px") } }
        case "switcher":
            Toggle("Show window previews", isOn: $settings.previews)
            Toggle(isOn: $settings.hidesPreviews) {
                Text("Hide previews while sharing the screen")
                Text("Cards show app icons instead while an app shares or records your screen.")
            }.disabled(!settings.previews)
        case "launcher":
            VStack(spacing: 10) {
                DeckEditor()
                Text("Click a square to choose an app. Drag a square to move it.").font(.callout).foregroundStyle(.secondary)
            }
        default: EmptyView()
        }
    }

    private static let help = [
        "windows": "Touch a spot to place the window. Swipe two fingers for halves, corners or the whole screen. Tap with two to tidy.",
        "switcher": "Slide on the left half for apps, on the right half for windows. The middle does nothing.",
        "controls": "Slide on the left half for brightness, on the right half for volume. Tap with two fingers to mute.",
        "launcher": "Your apps and plugins, always in the same place. Touch one and let go of the keys, or tap several in a row. Swipe two fingers up or down for more pages, sideways for plugins.",
    ]
}

private struct PluginRow: View {
    static let icon: CGFloat = 30, spacing: CGFloat = 10, indent = icon + spacing
    let feature: Feature, detail: String
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HStack(spacing: Self.spacing) {
            Image(systemName: NSImage(systemSymbolName: feature.symbol, accessibilityDescription: nil) == nil ? "puzzlepiece.extension" : feature.symbol)
                .font(.title2).frame(width: Self.icon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.name)
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(feature.plugin == nil ? nil : 2).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if feature.plugin != nil {
                Menu {
                    if settings.sources[feature.id]?.commit != nil { Button("Check for Update\u{2026}") { PluginActions.update(feature.id) } }
                    Button("Remove\u{2026}") { PluginActions.remove(feature) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(feature.name)")
            }
            HotkeyField(feature: feature, hand: settings.hand, hotkeys: $settings.hotkeys, suggestion: Settings.suggestion(feature.id, settings.hand))
        }
    }
}

/// Click, then hold Fn and let go, or press it with other keys.
struct HotkeyField: View {
    let feature: Feature, hand: Hand
    @Binding var hotkeys: [String: Hotkey]
    var suggestion: Hotkey?
    var scope = "" // tells this field from the one for the same plugin in another window
    @ObservedObject private var settings = Settings.shared
    @State private var best: Keys = []
    @State private var down: Keys = []
    @State private var monitor: Any?
    private var id: String { scope + feature.id }
    private var recording: Bool { settings.recording == id }
    private var current: Hotkey? { hotkeys[feature.id] }

    var body: some View {
        HStack(spacing: 4) {
            if let suggestion, current == nil, !recording, !hotkeys.values.contains(suggestion) {
                Button("Use \(text(suggestion))") { hotkeys[feature.id] = suggestion }.buttonStyle(.link).fixedSize()
            }
            Button { settings.recording = recording ? nil : id } label: {
                Text(recording ? (best.isEmpty ? "Press keys\u{2026}" : best.text(hand)) : current.map(text) ?? "Set Hotkey").frame(width: 110)
            }
            .tint(recording ? .accentColor : nil)
            .accessibilityLabel("Hotkey for \(feature.name)")
            .accessibilityValue(current.map(text) ?? "Not set")
            Button { hotkeys[feature.id] = nil } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .opacity(current == nil || recording ? 0 : 1)
                .disabled(current == nil || recording)
                .accessibilityLabel("Clear hotkey for \(feature.name)")
        }
        .onChange(of: settings.recording) { _, _ in if recording { listen() } else { drop() } }
        .onAppear { if recording { listen() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in if recording { settings.recording = nil } }
        .onDisappear { if recording { settings.recording = nil }; drop() }
    }

    private func text(_ h: Hotkey) -> String { h.text(hand, name: Keyboard.typed) }

    private func listen() {
        drop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { e in
            if e.type == .keyDown { pressed(e); return nil }
            down = Keys(flags: UInt64(e.modifierFlags.rawValue), hand: hand)
            if !down.isEmpty { best.formUnion(down) } else if !best.isEmpty { finish(Hotkey(best)) }
            return nil
        }
        Input.shared.onRecord = pressed
    }

    private func pressed(_ e: NSEvent) {
        guard recording, !e.isARepeat else { return }
        if e.keyCode == 53 && down.isEmpty { settings.recording = nil; return } // Esc
        finish(Hotkey(down, key: Int(e.keyCode)))
    }

    private func drop() {
        if let monitor { NSEvent.removeMonitor(monitor); Input.shared.onRecord = nil }
        monitor = nil; best = []; down = []
    }

    private func finish(_ keys: Hotkey) {
        settings.recording = nil
        // After this event is handled, because an alert runs its own event loop.
        DispatchQueue.main.async {
            let alert = NSAlert()
            func agreed(_ title: String, _ text: String, _ button: String) -> Bool {
                alert.messageText = title; alert.informativeText = text
                alert.addButton(withTitle: button); alert.addButton(withTitle: "Cancel")
                return alert.runModal() == .alertFirstButtonReturn
            }
            if let problem = keys.problem(hand) {
                alert.messageText = "\(text(keys)) can\u{2019}t be a hotkey"
                alert.informativeText = problem
                alert.runModal()
                return
            }
            let other = settings.features.first { $0.id != feature.id && hotkeys[$0.id] == keys }
            if let other {
                guard agreed("\(text(keys)) already opens \(other.name)", "Do you want it to open \(feature.name) instead?", "Change") else { return }
            } else if let use = keys.macOSUse(hand) {
                guard agreed("Use \(text(keys)) for \(feature.name)?", "macOS uses these keys to \(use). That will stop working while Padsnap is on.", "Use It") else { return }
            }
            var all = hotkeys.filter { $0.value != keys }
            all[feature.id] = keys
            hotkeys = all
        }
    }
}
