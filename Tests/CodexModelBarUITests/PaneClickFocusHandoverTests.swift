import XCTest
@testable import CodexModelBar

final class PaneClickFocusHandoverTests: XCTestCase {
    func testOldHelperBlocksNewOwnerUntilItsCodexHandlerIsDisabled() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let agents = home.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        let path = agents.appendingPathComponent("com.ethansk.agentflow.codex-focus-helper.plist")
        XCTAssertFalse(PaneClickFocusController.legacyHelperOwnsCodex(home: home))
        try Data("broken".utf8).write(to: path)
        XCTAssertTrue(PaneClickFocusController.legacyHelperOwnsCodex(home: home))
        var args = ["/opt/homebrew/bin/python3", "/some/retained/path/inspector.py", "--background"]
        try PropertyListSerialization.data(fromPropertyList: ["ProgramArguments": args], format: .xml, options: 0).write(to: path)
        XCTAssertTrue(PaneClickFocusController.legacyHelperOwnsCodex(home: home))
        args.append("--no-codex-focus")
        try PropertyListSerialization.data(fromPropertyList: ["ProgramArguments": args], format: .xml, options: 0).write(to: path)
        XCTAssertFalse(PaneClickFocusController.legacyHelperOwnsCodex(home: home))
    }

    func testExistingPauseAndFocusOptOutSurviveMigration() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent("Library/Application Support/AgentFlow/CodexFocusHelper/live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("preferences.json")
        XCTAssertTrue(PaneClickFocusController.legacyPreferenceAllowsFocus(home: home))
        for values in [["paused": false, "focus_inputs": true], ["paused": true, "focus_inputs": true], ["paused": false, "focus_inputs": false]] {
            try JSONSerialization.data(withJSONObject: values).write(to: path)
            XCTAssertEqual(PaneClickFocusController.legacyPreferenceAllowsFocus(home: home), !values["paused"]! && values["focus_inputs"]!)
        }
        try Data("broken".utf8).write(to: path)
        XCTAssertFalse(PaneClickFocusController.legacyPreferenceAllowsFocus(home: home))
    }

    func testImportedChoiceThenBelongsToModelBar() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "pane-focus-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: home); defaults.removePersistentDomain(forName: suite) }
        let folder = home.appendingPathComponent("Library/Application Support/AgentFlow/CodexFocusHelper/live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("preferences.json")
        try JSONSerialization.data(withJSONObject: ["paused": false, "focus_inputs": false]).write(to: path)
        XCTAssertFalse(PaneClickFocusController.importedPreference(in: defaults, home: home))
        try JSONSerialization.data(withJSONObject: ["paused": false, "focus_inputs": true]).write(to: path)
        XCTAssertFalse(PaneClickFocusController.importedPreference(in: defaults, home: home))
        defaults.set(true, forKey: "focusInputOnChatClick")
        XCTAssertTrue(PaneClickFocusController.importedPreference(in: defaults, home: home))
    }

    /// test_helper_runtime.py InstanceTests: a second copy cannot become another writer until the owner closes, and the lock file outlives that. — Claude Opus 5.5
    func testSecondCopyCannotBecomeAnotherCodexFocusWriter() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        var owner = PaneClickFocusController.writerLock(home: home)
        XCTAssertNotNil(owner)
        XCTAssertNil(PaneClickFocusController.writerLock(home: home)) // flock conflicts between separate opens, even inside one process.
        let file = home.appendingPathComponent("Library/Application Support/Codex Model Bar/pane-focus.lock")
        let inode = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        owner = nil
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int, inode)
        XCTAssertNotNil(PaneClickFocusController.writerLock(home: home))
    }
}
