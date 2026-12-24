import PadKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared

    var body: some View {
        Form {
            Section {
                ForEach(Feature.builtIn) { f in
                    PluginRow(feature: f, detail: Self.help[f.id] ?? "")
                    if f.id == "windows" {
                        Picker("Grid", selection: $settings.grid) { ForEach(2...4, id: \.self) { Text("\($0) x \($0)") } }
                        Picker("Padding", selection: $settings.padding) { ForEach([0, 4, 8, 12, 16, 24], id: \.self) { Text($0 == 0 ? "None" : "\($0) px") } }
                    }
                    if f.id == "switcher" {
                        Toggle("Show window previews", isOn: $settings.previews)
                    }
                }
            } header: { Text("Built-in") } footer: {
                Text("Hold a plugin's hotkey and touch the trackpad to use it. Let go of the keys to confirm, or press Esc to cancel.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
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
        .frame(width: 560, height: 620)
    }

    private static let help = [
        "windows": "Touch a spot to place the window. Tap with two fingers to tidy.",
        "switcher": "Slide on the left half for apps, on the right half for windows.",
        "launcher": "Reach every plugin with one hotkey.",
    ]
}

private struct PluginRow: View {
    let feature: Feature, detail: String
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: NSImage(systemSymbolName: feature.symbol, accessibilityDescription: nil) == nil ? "puzzlepiece.extension" : feature.symbol)
                .font(.title2).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.name)
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
            }
            Spacer()
            if feature.plugin != nil {
                Menu {
                    if settings.sources[feature.id]?.commit != nil { Button("Check for Update\u{2026}") { PluginActions.update(feature.id) } }
                    Button("Remove\u{2026}") { PluginActions.remove(feature) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(feature.name)")
            }
            HotkeyField(feature: feature)
        }
    }
}

/// Click, hold the keys, let go.
private struct HotkeyField: View {
    let feature: Feature
    @ObservedObject private var settings = Settings.shared
    @State private var best: Keys = []
    @State private var monitor: Any?
    private var recording: Bool { settings.recording == feature.id }

    var body: some View {
        HStack(spacing: 4) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? (best.isEmpty ? "Hold keys\u{2026}" : best.text) : settings.hotkeys[feature.id]?.text ?? "Set Hotkey")
                    .frame(width: 92)
            }
            .tint(recording ? .accentColor : nil)
            .accessibilityLabel("Hotkey for \(feature.name)")
            .accessibilityValue(settings.hotkeys[feature.id]?.text ?? "Not set")
            Button { settings.setHotkey(nil, for: feature.id) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .opacity(settings.hotkeys[feature.id] == nil || recording ? 0 : 1)
                .disabled(settings.hotkeys[feature.id] == nil || recording)
                .accessibilityLabel("Clear hotkey for \(feature.name)")
        }
        .onChange(of: settings.recording) { _, now in if now != feature.id { drop() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in if recording { stop() } }
        .onDisappear { if recording { stop() } }
    }

    private func start() {
        settings.recording = feature.id
        best = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { e in
            if e.type == .keyDown { stop(); return nil } // Esc, or a key that cannot be part of a hotkey
            let now = Keys(e.modifierFlags)
            if now.isEmpty { finish() } else { best.formUnion(now) }
            return nil
        }
    }

    private func drop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; best = []
    }

    private func stop() { drop(); settings.recording = nil }

    private func finish() {
        let keys = best
        stop()
        guard !keys.isEmpty else { return }
        // After this event is handled, because an alert runs its own event loop.
        DispatchQueue.main.async {
            let alert = NSAlert()
            if !keys.isUsable {
                alert.messageText = "\(keys.text) alone would get in the way of typing"
                alert.informativeText = "Add another key, or use Fn."
                alert.runModal()
                return
            }
            if let other = settings.owner(of: keys), other.id != feature.id {
                alert.messageText = "\(keys.text) already opens \(other.name)"
                alert.informativeText = "Do you want it to open \(feature.name) instead?"
                alert.addButton(withTitle: "Change"); alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            settings.setHotkey(keys, for: feature.id)
        }
    }
}

extension Keys {
    init(_ f: NSEvent.ModifierFlags) {
        self = []
        for (flag, key) in [(NSEvent.ModifierFlags.function, Keys.fn), (.control, .control), (.option, .option), (.shift, .shift), (.command, .command)] where f.contains(flag) { insert(key) }
    }
}
