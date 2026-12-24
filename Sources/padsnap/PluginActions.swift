import AppKit
import PadKit

/// Adding, updating and removing plugins, with the questions that go with it.
enum PluginActions {
    private static let store = PluginStore.standard

    static func addFromFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = "Choose"
        panel.message = "Choose a folder that contains plugin.json."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        report {
            let p = try Plugin(folder: folder)
            guard approve(p, from: "the folder \(p.folder.path)", commit: nil, button: "Add") else { return }
            try store.addFolder(folder)
            askForHotkey(p)
        }
    }

    static func addFromGit() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "owner/repo or https://\u{2026}"
        let alert = NSAlert()
        alert.messageText = "Add a plugin from Git"
        alert.informativeText = "Add #tag at the end to choose a version."
        alert.accessoryView = field
        alert.addButton(withTitle: "Continue"); alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        report { fetch(try PluginStore.parse(field.stringValue), replacing: nil) }
    }

    static func update(_ id: String) {
        guard let source = store.sources()[id] else { return }
        background({ try store.newCommit(for: id) }) { commit in
            if commit == nil { say("\(id) is up to date.", "") } else { fetch(source, replacing: id) }
        }
    }

    static func remove(_ feature: Feature) {
        let alert = NSAlert(), linked = store.sources()[feature.id]?.commit == nil
        alert.messageText = "Remove \(feature.name)?"
        alert.informativeText = linked ? "Your folder stays where it is." : "It moves to the Trash."
        alert.addButton(withTitle: "Remove"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        report {
            try store.remove(feature.id)
            Settings.shared.hotkeys[feature.id] = nil
        }
    }

    private static func fetch(_ source: PluginSource, replacing old: String?) {
        background({ try store.download(source) }) { got in
            report {
                guard approve(got.plugin, from: got.source.url, commit: got.source.commit, button: old == nil ? "Add" : "Update") else {
                    store.discard(got.plugin)
                    return
                }
                do {
                    try store.install(got.plugin, from: got.source, replacing: old)
                    if old == nil { askForHotkey(got.plugin) }
                } catch { store.discard(got.plugin); throw error }
            }
        }
    }

    /// Starts recording in the new row of the settings page. Esc leaves it unset.
    private static func askForHotkey(_ p: Plugin) {
        DispatchQueue.main.async { Settings.shared.recording = p.manifest.id }
    }

    private static func approve(_ p: Plugin, from: String, commit: String?, button: String) -> Bool {
        let m = p.manifest, alert = NSAlert()
        alert.messageText = "\(button) \u{201C}\(m.name)\u{201D}?"
        alert.informativeText = """
        \(m.description.map { $0.prefix(200) + "\n\n" } ?? "")From \(from)\(commit.map { "\nVersion \($0.prefix(7))" } ?? "")
        Runs: \(m.run.joined(separator: " "))

        Plugins are programs. This one can read your files and use the internet, like any app you run. \
        It does not get Padsnap's access to your windows. Only add plugins you trust.
        """
        alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: button)
        return alert.runModal() == .alertSecondButtonReturn
    }

    private static func background<T>(_ work: @escaping () throws -> T, then: @escaping (T) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result(catching: work)
            DispatchQueue.main.async { report { then(try result.get()) } }
        }
    }

    private static func report(_ work: () throws -> Void) {
        do { try work(); Settings.shared.reloadPlugins() } catch { say("That did not work", error.localizedDescription) }
    }

    private static func say(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title; alert.informativeText = text
        alert.runModal()
    }
}
