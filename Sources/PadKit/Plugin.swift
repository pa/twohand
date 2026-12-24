import Foundation

public struct PluginError: LocalizedError {
    public let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// plugin.json. See PLUGINS.md.
public struct PluginManifest: Codable, Equatable {
    public let api: Int
    public let id, name: String
    public let run: [String]
    public let icon, version, author, description: String?
}

/// One card a plugin wants to show.
public struct PluginItem: Codable, Equatable {
    public let id, title: String
    public let detail, symbol, image: String?
}

/// A folder with a plugin.json and a program. The program runs as its own process, once per question.
public struct Plugin {
    public static let api = 1
    public let manifest: PluginManifest
    public let folder: URL

    public init(folder: URL) throws {
        let folder = folder.resolvingSymlinksInPath()
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("plugin.json")) else {
            throw PluginError("There is no plugin.json at the top level, so this is not a Padsnap plugin.")
        }
        do { manifest = try JSONDecoder().decode(PluginManifest.self, from: data) } catch {
            throw PluginError("plugin.json is not valid: \(Self.explain(error))")
        }
        self.folder = folder
        guard manifest.api == Self.api else { throw PluginError("This plugin needs plugin API \(manifest.api). This version of Padsnap supports \(Self.api).") }
        guard manifest.id.range(of: "^[a-z0-9][a-z0-9-]{0,63}$", options: .regularExpression) != nil else {
            throw PluginError("The plugin id may only use lowercase letters, digits and dashes.")
        }
        guard !manifest.name.isEmpty, manifest.name.count <= 40 else { throw PluginError("The plugin name must be 1 to 40 characters.") }
        _ = try program()
    }

    /// The program must be inside the plugin's own folder, so what you approve is what runs.
    func program() throws -> URL {
        guard let first = manifest.run.first else { throw PluginError("\"run\" is empty.") }
        let file = folder.appendingPathComponent(first).resolvingSymlinksInPath()
        guard file.path.hasPrefix(folder.path + "/") else { throw PluginError("\"run\" must name a file inside the plugin folder.") }
        guard FileManager.default.isExecutableFile(atPath: file.path) else { throw PluginError("\(first) is missing or not executable (chmod +x).") }
        return file
    }

    /// Blocks until the plugin answers, so call it off the main thread.
    public func items(frontApp: String?) throws -> [PluginItem] {
        struct Answer: Codable { let items: [PluginItem] }
        let out = try call("list", ["app": frontApp ?? ""])
        do { return Array(try JSONDecoder().decode(Answer.self, from: out).items.prefix(100)) } catch {
            throw PluginError("The answer to \"list\" is not valid: \(Self.explain(error))")
        }
    }

    public func pick(_ item: String, frontApp: String?) throws {
        _ = try call("pick", ["item": item, "app": frontApp ?? ""])
    }

    private func call(_ verb: String, _ input: [String: String]) throws -> Data {
        let file = try program()
        return try Runner.run(file.path, Array(manifest.run.dropFirst()) + [verb], in: folder.path,
                              input: JSONEncoder().encode(input), timeout: 5)
    }

    private static func explain(_ error: Error) -> String {
        switch error as? DecodingError {
        case .keyNotFound(let k, _)?: return "\"\(k.stringValue)\" is missing."
        case .typeMismatch(_, let c)?, .valueNotFound(_, let c)?: return "\"\(c.codingPath.map(\.stringValue).joined(separator: "."))\" has the wrong type."
        default: return "it is not JSON."
        }
    }
}

enum Runner {
    /// macOS lets a program use the permissions of the app that started it. This makes the program answer for itself,
    /// so a plugin does not get Padsnap's access to other apps' windows. Private, and there is no public equivalent.
    private static let disclaim: (@convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32)? = {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim").map { unsafeBitCast($0, to: (@convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32).self) }
    }()

    static var environment: [String: String] {
        let mine = ProcessInfo.processInfo.environment, home = NSHomeDirectory()
        var e = mine.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "SSH_AUTH_SOCK"].contains($0.key) }
        e["HOME"] = home
        e["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return e
    }

    static func run(_ path: String, _ arguments: [String], in folder: String, input: Data = Data(), extra: [String: String] = [:], timeout: Double) throws -> Data {
        var attr: posix_spawnattr_t?, files: posix_spawn_file_actions_t?
        posix_spawnattr_init(&attr); posix_spawn_file_actions_init(&files)
        defer { posix_spawnattr_destroy(&attr); posix_spawn_file_actions_destroy(&files) }
        guard let disclaim, disclaim(&attr, 1) == 0 else { throw PluginError("This version of macOS cannot separate plugins from Padsnap, so they are off.") }
        // Its own group, so a timeout also stops whatever it started.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attr, 0)

        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        posix_spawn_file_actions_adddup2(&files, stdin.fileHandleForReading.fileDescriptor, 0)
        posix_spawn_file_actions_adddup2(&files, stdout.fileHandleForWriting.fileDescriptor, 1)
        posix_spawn_file_actions_adddup2(&files, stderr.fileHandleForWriting.fileDescriptor, 2)
        posix_spawn_file_actions_addchdir_np(&files, folder)

        var argv = ([path] + arguments).map { strdup($0) } + [nil]
        var envp = environment.merging(extra) { $1 }.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, path, &files, &attr, &argv, &envp)
        for h in [stdin.fileHandleForReading, stdout.fileHandleForWriting, stderr.fileHandleForWriting] { try? h.close() }
        guard status == 0 else { throw PluginError("It could not start: \(String(cString: strerror(status))).") }

        let lock = NSLock(), group = DispatchGroup()
        var out = Data(), err = Data(), timedOut = false
        func read(_ h: FileHandle, _ keep: @escaping (Data) -> Bool) {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                while case let d = h.availableData, !d.isEmpty { lock.lock(); let more = keep(d); lock.unlock(); if !more { kill(-pid, SIGKILL) } }
                group.leave()
            }
        }
        read(stdout.fileHandleForReading) { out.append($0); return out.count < 4_000_000 }
        read(stderr.fileHandleForReading) { if err.count < 4000 { err.append($0) }; return true }
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) // it may exit without reading
        try? stdin.fileHandleForWriting.write(contentsOf: input)
        try? stdin.fileHandleForWriting.close()

        if group.wait(timeout: .now() + timeout) == .timedOut { timedOut = true; kill(-pid, SIGKILL); group.wait() }
        var code: Int32 = 0
        while waitpid(pid, &code, 0) == -1 && errno == EINTR {}
        if timedOut { throw PluginError("It took longer than \(Int(timeout)) seconds.") }
        guard code == 0 else {
            let last = String(decoding: err, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? "it stopped with an error"
            throw PluginError(String(last.prefix(200)))
        }
        return out
    }
}
