import XCTest
@testable import PadKit

final class PluginTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("padsnap-tests-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    @discardableResult
    func make(_ name: String, script: String, json: String? = nil) throws -> URL {
        let f = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        try (json ?? #"{"api":1,"id":"demo","name":"Demo","run":["main.sh"]}"#).write(to: f.appendingPathComponent("plugin.json"), atomically: true, encoding: .utf8)
        try ("#!/bin/sh\n" + script).write(to: f.appendingPathComponent("main.sh"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.appendingPathComponent("main.sh").path)
        return f
    }
    func message(_ work: () throws -> Void) -> String { do { try work(); return "" } catch { return error.localizedDescription } }

    func testListAndPick() throws {
        let f = try make("a", script: """
        if [ "$1" = list ]; then in=$(cat); echo '{"items":[{"id":"1","title":"One","detail":"'"$(pwd | xargs basename)"'"}]}'; else cat > picked; fi
        """)
        let p = try Plugin(folder: f)
        XCTAssertEqual(try p.items(frontApp: "x"), [PluginItem(id: "1", title: "One", detail: "a", symbol: nil, image: nil)])
        try p.pick("1", frontApp: "com.example")
        let sent = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: f.appendingPathComponent("picked")))
        XCTAssertEqual(sent, ["item": "1", "app": "com.example"])
    }

    func testBadPluginsSayWhy() throws {
        func load(_ json: String) -> String { message { _ = try Plugin(folder: make("b", script: "", json: json)) } }
        XCTAssertTrue(load(#"{"api":1,"id":"x","run":["main.sh"]}"#).contains("\"name\" is missing"))
        XCTAssertTrue(load(#"{"api":2,"id":"x","name":"X","run":["main.sh"]}"#).contains("API 2"))
        XCTAssertTrue(load(#"{"api":1,"id":"../x","name":"X","run":["main.sh"]}"#).contains("lowercase"))
        XCTAssertTrue(load(#"{"api":1,"id":"x","name":"X","run":["../../../../../../../../bin/sh"]}"#).contains("inside"))
        XCTAssertTrue(load(#"{"api":1,"id":"x","name":"X","run":["nope"]}"#).contains("not executable"))
        XCTAssertTrue(load("nope").contains("not JSON"))
        let crash = try Plugin(folder: make("c", script: "echo oops >&2; exit 3"))
        XCTAssertEqual(message { _ = try crash.items(frontApp: nil) }, "oops")
        let junk = try Plugin(folder: make("d", script: "echo hi"))
        XCTAssertTrue(message { _ = try junk.items(frontApp: nil) }.contains("not JSON"))
    }

    func testASlowPluginAndItsChildrenAreStopped() throws {
        let f = try make("slow", script: "sleep 30 & echo $! > child; wait")
        let p = try Plugin(folder: f), start = Date()
        XCTAssertTrue(message { _ = try p.items(frontApp: nil) }.contains("longer than 5"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 7)
        usleep(200_000)
        let child = pid_t(try String(contentsOf: f.appendingPathComponent("child"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
        XCTAssertEqual(kill(child, 0), -1)
    }

    func testGitAddresses() throws {
        XCTAssertEqual(try PluginStore.parse("me/tool#v1.2"), PluginSource(url: "https://github.com/me/tool", ref: "v1.2", commit: nil))
        XCTAssertEqual(try PluginStore.parse(" https://gitlab.com/a/b.git ").url, "https://gitlab.com/a/b.git")
        XCTAssertEqual(try PluginStore.parse("git@github.com:a/b.git").url, "git@github.com:a/b.git")
        for bad in ["", "http://x.com/a", "ext::sh -c id", "--upload-pack=x", "file:///tmp/x", "git@-oProxyCommand=x:a", "me/tool#--x", "https://user:pw@x.com/a"] {
            XCTAssertThrowsError(try PluginStore.parse(bad), bad)
        }
    }

    func testFolderIsLinkedAndRemovingKeepsIt() throws {
        let f = try make("mine", script: "echo '{\"items\":[]}'"), store = PluginStore(root: dir.appendingPathComponent("store"))
        try store.addFolder(f)
        XCTAssertEqual(store.installed().map(\.manifest.id), ["demo"])
        XCTAssertThrowsError(try store.addFolder(f))
        try store.remove("demo")
        XCTAssertTrue(store.installed().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.appendingPathComponent("main.sh").path))
    }

    func testGitInstallStaysOnTheApprovedCommitUntilUpdated() throws {
        let f = try make("repo", script: "echo '{\"items\":[]}'"), store = PluginStore(root: dir.appendingPathComponent("store"))
        store.protocols = "file"
        func git(_ a: String...) throws {
            _ = try Runner.run("/usr/bin/git", ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + a, in: f.path, timeout: 20)
        }
        try git("init", "-q"); try git("add", "."); try git("commit", "-qm", "1")
        let source = PluginSource(url: "file://" + f.path, ref: nil, commit: nil)
        let got = try store.download(source)
        XCTAssertTrue(store.installed().isEmpty) // nothing is installed before approval
        try store.install(got.plugin, from: got.source)
        XCTAssertEqual(store.installed().count, 1)
        XCTAssertNil(try store.newCommit(for: "demo"))

        try "new".write(to: f.appendingPathComponent("note"), atomically: true, encoding: .utf8)
        try git("add", "."); try git("commit", "-qm", "2")
        XCTAssertNotNil(try store.newCommit(for: "demo"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.root.appendingPathComponent("demo/note").path))

        store.protocols = "https:ssh"
        XCTAssertThrowsError(try store.download(source)) // the app itself never clones from file addresses
    }
}
