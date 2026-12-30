import Foundation
import SQLite3
@testable import CodexModelBar
import XCTest

final class CodexPinnedChatRouteTests: XCTestCase {
    private typealias Route = CodexPinnedChatRoute
    private let first = UUID(), middle = UUID(), last = UUID()

    func testUnpinMovesUpFromEveryPositionAndWrapsAtTheTop() {
        let order = [first, middle, last]
        for (source, target) in [(first, last), (middle, first), (last, middle)] {
            let before = Route(owner: "account", pins: order, selected: source)
            let after = Route(owner: before.owner, pins: order.filter { $0 != source }, selected: source)
            XCTAssertEqual(before.decision(after: before), .waiting)
            XCTAssertEqual(before.decision(after: after), .open(target))
        }
        let only = Route(owner: "account", pins: [first], selected: first)
        XCTAssertEqual(only.decision(after: Route(owner: "account", pins: [], selected: first)), .cancel)
    }

    func testPinNeverNavigatesRegardlessOfInsertionPosition() {
        let start = Route(owner: "account", pins: [first, last], selected: middle)
        XCTAssertNil(start.unpinDestination)
        for order in [[middle, first, last], [first, middle, last], [first, last, middle]] {
            XCTAssertEqual(start.decision(after: Route(owner: start.owner, pins: order, selected: middle)), .cancel)
        }
    }

    func testIgnoreOtherPinChangesSwitchesAndReorders() {
        let before = Route(owner: "account", pins: [first, middle, last], selected: middle)
        for invalid in [
            Route(owner: before.owner, pins: [first, middle], selected: middle),
            Route(owner: before.owner, pins: [last, first], selected: middle),
            Route(owner: before.owner, pins: [first, last], selected: last),
            Route(owner: before.owner, pins: [first], selected: middle),
            Route(owner: "another", pins: [first, last], selected: middle)
        ] {
            XCTAssertEqual(before.decision(after: invalid), .cancel)
        }
    }

    @MainActor
    func testOpensExactlyOnceAfterDelayedChangeAndReadsBackTheActualDestination() async {
        let before = Route(owner: "account", pins: [first, middle, last], selected: middle)
        var reads = 0
        var opens = [UUID]()
        await before.advance(allowed: { true }, read: {
            reads += 1
            if reads == 1 { return nil }
            if reads == 2 { return before }
            return Route(owner: before.owner, pins: [self.first, self.last], selected: reads < 5 ? self.middle : self.first)
        }, open: { opens.append($0); return true })
        XCTAssertEqual(opens, [first])
        XCTAssertEqual(reads, 5)
    }

    @MainActor
    func testLossOfFocusOrSessionAndCancellationNeverOpenAChat() async {
        let before = Route(owner: "account", pins: [first, middle], selected: middle)
        let after = Route(owner: before.owner, pins: [first], selected: middle)
        var active = true
        await before.advance(allowed: { active }, read: { active = false; return after },
                             open: { _ in XCTFail("focus changed"); return false })
        let pending = Task {
            await before.advance(allowed: { true }, read: { after },
                                 open: { _ in XCTFail("action cancelled"); return false })
        }
        pending.cancel()
        await pending.value
    }

    func testReadsOnlyTheActiveOwnerAndUnderstandsBothFormsOfChatNavigation() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNil(Route.read(from: file))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        func execute(_ sql: String) { XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK) }
        execute("""
            CREATE TABLE settings(scope TEXT, key TEXT, value TEXT, PRIMARY KEY(scope, key));
            INSERT INTO settings VALUES
             ('global','electron-renderer-content-owner','"active"'),
             ('electron-owner-atoms:inactive','app-server-pinned-thread-order-v1','[]'),
             ('electron-owner-atoms:inactive','desktop-last-route-v1','"/local/\(last)"'),
             ('electron-owner-atoms:active','app-server-pinned-thread-order-v1','["\(first)","\(middle)"]'),
             ('electron-owner-atoms:active','desktop-last-route-v1','{"route":"/local/\(middle)"}');
            """)
        XCTAssertEqual(Route.read(from: file), Route(owner: "electron-owner-atoms:active", pins: [first, middle], selected: middle))
        execute("UPDATE settings SET value = '\"/local/\(first)\"' WHERE key = 'desktop-last-route-v1'")
        XCTAssertEqual(Route.read(from: file)?.selected, first)
        execute("UPDATE settings SET value = '\"/remote/\(first)\"' WHERE key = 'desktop-last-route-v1'")
        XCTAssertNil(Route.read(from: file))
        execute("UPDATE settings SET value = '\"/local/\(first)\"' WHERE key = 'desktop-last-route-v1'")
        execute("UPDATE settings SET value = '[\"\(first)\",\"\(first)\"]' WHERE key = 'app-server-pinned-thread-order-v1'")
        XCTAssertNil(Route.read(from: file))
    }
}
