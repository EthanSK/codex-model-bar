import CodexNativeControls
import Foundation
import SQLite3
import XCTest
@testable import CodexModelBar

/// Drive real SQLite commits in a disposable directory. No live pin or
/// Notification Centre access, even when run inside a logged-in Mac session.
final class CodexPinNotificationsTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var file: URL { directory.appendingPathComponent(".codex-global-state.sqlite") }
    private let a = UUID().uuidString.lowercased(), b = UUID().uuidString.lowercased()
    private let reads = DispatchSemaphore(value: 0), changes = DispatchSemaphore(value: 0)
    private var watcher: CodexPinWatcher?
    private var notices = [CodexChatNotice]()
    private var writer: OpaquePointer?

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(directory.appendingPathComponent("state_5.sqlite").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
            CREATE TABLE threads(id TEXT, name TEXT, title TEXT);
            INSERT INTO threads VALUES('\(a)', 'Chat A', 'Private A'), ('\(b)', 'Chat B', 'Private B');
            """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        try create(file)
    }

    override func tearDownWithError() throws {
        watcher?.stop()
        sqlite3_close(writer)
        try FileManager.default.removeItem(at: directory)
    }

    func testDirectAndBackgroundChangesWithoutAnOpenChatAndNoIdleReads() throws {
        XCTAssertNil(CodexPinnedChatRoute.read(from: file))
        watch()
        XCTAssertEqual(reads.wait(timeout: .now() + 0.25), .timedOut)
        write(#"["\#(a)","\#(b)"]"#)
        expect(b, true, "Chat B")
        write(#"["\#(b)","\#(a)"]"#)
        quiet()
        write(#"["\#(a)"]"#)
        expect(b, false, "Chat B")
        watcher?.stop()
        watch()
        quiet()
    }

    func testWALOnlyChangesNotifyOnceAndRollbackIsSilent() throws {
        execute("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;")
        watch()
        execute("BEGIN")
        write("[]")
        execute("ROLLBACK")
        quiet()
        write("[]")
        expect(a, false, "Chat A")
        write("[]")
        execute("PRAGMA wal_checkpoint(TRUNCATE)")
        quiet()
    }

    func testMalformedDataKeepsBaselineButOwnerChangeAndReplacementStartFresh() throws {
        watch()
        write("broken")
        quiet()
        write(#"["\#(a)","\#(a)"]"#)
        quiet()
        write("[]")
        expect(a, false, "Chat A")
        execute("UPDATE settings SET value = '\"second\"' WHERE scope = 'global'")
        quiet()
        write("[]", owner: "second")
        expect(b, false, "Chat B")
        sqlite3_close(writer)
        let next = directory.appendingPathComponent("new.sqlite")
        try create(next)
        sqlite3_close(writer)
        XCTAssertEqual(rename(next.path, file.path), 0)
        XCTAssertEqual(sqlite3_open(file.path, &writer), SQLITE_OK)
        quiet()
        write("[]")
        expect(a, false, "Chat A")
    }

    private func watch() {
        let watcher = CodexPinWatcher(file: file, read: { [reads] file in
            defer { reads.signal() }
            return CodexPinSnapshot.read(from: file, busyMilliseconds: 100)
        }, send: { [weak self] notice in
            self?.notices.append(notice)
            self?.changes.signal()
        })
        self.watcher = watcher
        watcher.start()
        XCTAssertEqual(reads.wait(timeout: .now() + 2), .success)
    }

    private func expect(_ id: String, _ pinned: Bool, _ name: String, line: UInt = #line) {
        XCTAssertEqual(changes.wait(timeout: .now() + 2), .success, line: line)
        XCTAssertEqual(notices.last, CodexChatNotice(threadID: id, isPinned: pinned, chatName: name), line: line)
    }

    private func quiet(line: UInt = #line) {
        XCTAssertEqual(changes.wait(timeout: .now() + 0.3), .timedOut, line: line)
    }

    private func create(_ path: URL) throws {
        XCTAssertEqual(sqlite3_open(path.path, &writer), SQLITE_OK)
        execute("""
            CREATE TABLE settings(scope TEXT, key TEXT, value TEXT);
            INSERT INTO settings VALUES ('global','electron-renderer-content-owner','"first"'),
                ('electron-owner-atoms:first','app-server-pinned-thread-order-v1','["\(a)"]'),
                ('electron-owner-atoms:second','app-server-pinned-thread-order-v1','["\(b)"]');
            """)
    }

    private func write(_ value: String, owner: String = "first") {
        execute("UPDATE settings SET value = '\(value)' WHERE scope = 'electron-owner-atoms:\(owner)'")
    }

    private func execute(_ sql: String) {
        XCTAssertEqual(sqlite3_exec(writer, sql, nil, nil, nil), SQLITE_OK)
    }
}
