import Foundation

/// Where a plugin came from. `commit` is the exact version the user approved; nothing changes until they approve another.
public struct PluginSource: Codable, Equatable {
    public let url: String
    public let ref, commit: String?
}

/// Installed plugins: one folder each. A plugin added from the Mac is a link, so edits show at once.
public final class PluginStore {
    public let root: URL
    static let reserved: Set = ["windows", "switcher", "launcher", "controls"] // the built-in plugins
    private let fm = FileManager.default
    private var sourcesFile: URL { root.appendingPathComponent("sources.json") }
    /// Tests clone from a folder; the app allows only encrypted transports.
    var protocols = "https:ssh"

    public init(root: URL) { self.root = root }

    public static let standard = PluginStore(root: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Padsnap/Plugins"))

    public func installed() -> [Plugin] {
        let names = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        return names.sorted().compactMap { name in
            guard let p = try? Plugin(folder: root.appendingPathComponent(name)), p.manifest.id == name else { return nil }
            return p
        }
    }

    public func sources() -> [String: PluginSource] {
        (try? Data(contentsOf: sourcesFile)).flatMap { try? JSONDecoder().decode([String: PluginSource].self, from: $0) } ?? [:]
    }

    @discardableResult
    public func addFolder(_ folder: URL) throws -> Plugin {
        let p = try Plugin(folder: folder), place = root.appendingPathComponent(p.manifest.id)
        try checkFree(p.manifest.id)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: place, withDestinationURL: p.folder)
        try record(p.manifest.id, PluginSource(url: p.folder.path, ref: nil, commit: nil))
        return p
    }

    /// Accepts owner/repo for GitHub, an https address, or git@host:path, each with an optional #tag-or-branch.
    public static func parse(_ text: String) throws -> PluginSource {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "#", maxSplits: 1).map(String.init)
        let ref = parts.count > 1 ? parts[1] : nil
        guard let url = parts.first else { throw PluginError("Enter a Git address.") }
        func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil }
        if let ref, !matches(ref, "[A-Za-z0-9_][A-Za-z0-9._/-]*") { throw PluginError("\"\(ref)\" is not a tag or branch name.") }
        if matches(url, "[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+") { return PluginSource(url: "https://github.com/\(url)", ref: ref, commit: nil) }
        guard matches(url, "https://[^\\s@]+") || matches(url, "git@[A-Za-z0-9][A-Za-z0-9.-]*:[^\\s-]\\S*") else {
            throw PluginError("Use owner/repo, an https address, or git@host:owner/repo.")
        }
        return PluginSource(url: url, ref: ref, commit: nil)
    }

    /// Downloads without running anything. Show the result to the user, then `install` or `discard` it.
    public func download(_ source: PluginSource) throws -> (plugin: Plugin, source: PluginSource) {
        let folder = fm.temporaryDirectory.appendingPathComponent("padsnap-\(UUID().uuidString)")
        do {
            _ = try git(["clone", "--quiet", "--depth", "1"] + (source.ref.map { ["--branch", $0] } ?? []) + ["--", source.url, folder.path])
            let commit = try git(["-C", folder.path, "rev-parse", "HEAD"])
            return (try Plugin(folder: folder), PluginSource(url: source.url, ref: source.ref, commit: commit))
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    public func discard(_ plugin: Plugin) { try? fm.removeItem(at: plugin.folder) }

    /// `replacing` is the plugin being updated, whose id must not change.
    public func install(_ plugin: Plugin, from source: PluginSource, replacing old: String? = nil) throws {
        let id = plugin.manifest.id, place = root.appendingPathComponent(id)
        if let old {
            guard old == id else { throw PluginError("The update changed the plugin's id from \(old) to \(id).") }
        } else { try checkFree(id) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        if old != nil { try fm.trashItem(at: place, resultingItemURL: nil) }
        try fm.moveItem(at: plugin.folder, to: place)
        try record(id, source)
    }

    /// The newest commit, or nil if the installed one is current.
    public func newCommit(for id: String) throws -> String? {
        guard let s = sources()[id], let have = s.commit else { return nil }
        let lines = try git(["ls-remote", "--", s.url] + (s.ref.map { ["refs/heads/\($0)", "refs/tags/\($0)", "refs/tags/\($0)^{}"] } ?? ["HEAD"])).split(separator: "\n")
        // An annotated tag also lists the commit it points to, last.
        guard let latest = lines.last?.split(separator: "\t").first.map(String.init) else { throw PluginError("The source no longer has this version.") }
        return latest == have ? nil : latest
    }

    /// A linked folder is only unlinked. A downloaded one goes to the Trash.
    public func remove(_ id: String) throws {
        let place = root.appendingPathComponent(id)
        if (try? fm.destinationOfSymbolicLink(atPath: place.path)) != nil { try fm.removeItem(at: place) } else { try fm.trashItem(at: place, resultingItemURL: nil) }
        try record(id, nil)
    }

    private func checkFree(_ id: String) throws {
        guard !Self.reserved.contains(id) else { throw PluginError("Padsnap already uses the id \(id).") }
        if (try? fm.attributesOfItem(atPath: root.appendingPathComponent(id).path)) != nil { throw PluginError("A plugin called \(id) is already installed. Remove it first.") }
    }

    private func record(_ id: String, _ source: PluginSource?) throws {
        var all = sources()
        all[id] = source
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(all).write(to: sourcesFile, options: .atomic)
    }

    private func git(_ arguments: [String]) throws -> String {
        let extra = ["GIT_ALLOW_PROTOCOL": protocols, "GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": "ssh -oBatchMode=yes"]
        let out = try Runner.run("/usr/bin/git", arguments, in: NSTemporaryDirectory(), extra: extra, timeout: 60)
        return String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
