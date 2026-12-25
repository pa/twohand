import PadKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    /// Opens the setup window, for another hand if one is given.
    let setUp: (Hand?) -> Void
    let tour: () -> Void
    let allowPreviews: () -> Void
    @State private var access = Access.allowed
    @State private var checked = Updates.lastCheck
    @State private var recording = Previews.allowed

    var body: some View {
        Form {
            Section {
                Picker("Trackpad hand", selection: Binding(get: { settings.hand.other }, set: { setUp($0.other) })) {
                    Text("Left").tag(Hand.left); Text("Right").tag(Hand.right)
                }.pickerStyle(.segmented)
                LabeledContent("Hotkeys and practice") {
                    HStack {
                        Button("Take the Tour\u{2026}", action: tour)
                        Button("Set Up Again\u{2026}") { setUp(nil) }
                    }
                }
            }
            Section {
                ForEach(Feature.all) { f in
                    PluginRow(feature: f)
                    Group {
                        Toggle(isOn: Binding(get: { !settings.hidden.contains(f.id) }, set: { if $0 { settings.hidden.remove(f.id) } else { settings.hidden.insert(f.id) } })) {
                            Text("Show on screen")
                            Text("Turn this off once your fingers know the way. The gestures stay the same.")
                        }
                        f.options()
                    }
                        .padding(.leading, PluginRow.indent) // under the plugin's name
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + PluginRow.indent }
                }
            } header: { Text("Plugins") } footer: {
                Text("Press a plugin's hotkey and touch the trackpad to use it. Only \(Keys.fn.text(settings.hand)) has to stay down. Let go to confirm, or press Esc to cancel. \(Hotkey.name(of: Hotkey.undoKey(settings.hand), typed: Keyboard.typed(Hotkey.undoKey(settings.hand)))) undoes the last window change.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            }
            Section("Permissions") {
                permission(Access.name, "Needed to move windows and read your hotkeys." + (access ? "" : " " + Access.steps), access) {
                    if access { Access.openPage() } else { Access.ask() }
                }
                permission("Screen Recording", "Optional. Shows a picture of each window when you switch. Pictures never leave your Mac.", recording) {
                    if recording { open("Privacy_ScreenCapture") } else { allowPreviews() }
                }
            }
            if Updates.controller != nil {
                Section("Updates") {
                    LabeledContent {
                        Button("Check for Updates\u{2026}", action: Updates.check)
                    } label: {
                        Text("Twohand \(Updates.version)")
                        Text(checked.map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not checked yet")
                    }
                    Toggle("Install updates automatically", isOn: Binding(get: { Updates.automatic }, set: { Updates.automatic = $0 }))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 580, height: 720)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if access != Access.allowed { access.toggle() }
            if recording != Previews.allowed { recording.toggle() }
            if checked != Updates.lastCheck { checked = Updates.lastCheck }
        }
    }

    private func permission(_ name: String, _ why: String, _ on: Bool, _ change: @escaping () -> Void) -> some View {
        LabeledContent {
            HStack(spacing: 12) {
                if on { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                Button(on ? "Change\u{2026}" : "Allow\u{2026}", action: change)
            }
        } label: { Text(name); Text(why) }
    }

    private func open(_ page: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!)
    }
}

private struct PluginRow: View {
    static let icon: CGFloat = 30, spacing: CGFloat = 10, indent = icon + spacing
    let feature: Feature
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HStack(spacing: Self.spacing) {
            Image(systemName: feature.symbol)
                .font(.title2).frame(width: Self.icon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.name)
                Text(feature.help).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HotkeyField(feature: feature, hand: settings.hand, hotkeys: $settings.hotkeys, suggestion: feature.suggestion(for: settings.hand))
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
            let other = Feature.all.first { $0.id != feature.id && hotkeys[$0.id] == keys }
            if let other {
                guard agreed("\(text(keys)) already opens \(other.name)", "Do you want it to open \(feature.name) instead?", "Change") else { return }
            } else if let use = keys.macOSUse(hand) {
                guard agreed("Use \(text(keys)) for \(feature.name)?", "macOS uses these keys to \(use). That will stop working while Twohand is on.", "Use It") else { return }
            }
            var all = hotkeys.filter { $0.value != keys }
            all[feature.id] = keys
            hotkeys = all
        }
    }
}
