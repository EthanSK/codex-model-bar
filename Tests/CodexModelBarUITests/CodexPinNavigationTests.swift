import ApplicationServices
@testable import CodexModelBar
import XCTest

final class CodexPinNavigationTests: XCTestCase {
    typealias Row = CodexPinNavigation.Row
    let pinned = AXUIElementCreateApplication(200)
    let recents = AXUIElementCreateApplication(201)

    private func row(_ id: Int32, selected: Bool = false, recent: Bool = false, name: String? = nil) -> Row {
        Row(button: AXUIElementCreateApplication(id), title: name ?? "Chat \(id)",
            selected: selected, list: recent ? recents : pinned)
    }

    func testUnpinLastChoosesAboveEvenWhenRecentsIsVisible() throws {
        let last = row(3, selected: true)
        for suffix in [[], [row(4, recent: true), row(5, recent: true)]] {
            let before = [row(1), row(2), last] + suffix
            let nav = try XCTUnwrap(plan(before, pinned: true))
            let moved = row(30, selected: true, recent: true, name: last.title)
            let target = nav.target(in: [row(1), row(2), moved] + suffix, pinned: false)
            XCTAssertEqual(target?.button, row(2).button)
        }
    }

    func testUnpinGoesUpAndWrapsAtTheFirstPin() throws {
        for (index, expected) in [(0, 3), (1, 0), (2, 1), (3, 2)] {
            let before = (1...4).map { row(Int32($0), selected: $0 == index + 1) } + [row(8, recent: true)]
            let nav = try XCTUnwrap(plan(before, pinned: true))
            var after = before
            let moved = after.remove(at: index)
            after.append(row(99, selected: true, recent: true, name: moved.title))
            XCTAssertEqual(nav.target(in: after, pinned: false)?.button, before[expected].button)
        }
    }

    func testTopWrapSurvivesShiftedButtonOnlyWithTheSameUniqueNode() throws {
        let original = Row(button: row(3).button, title: "Last", selected: false, list: pinned, nodeID: "123")
        let nav = try XCTUnwrap(plan([row(1, selected: true), row(2), original], pinned: true))
        let moved = row(10, selected: true, recent: true, name: "Chat 1")
        let shifted = Row(button: row(4).button, title: "Last", selected: false, list: pinned, nodeID: "123")
        let replaced = Row(button: original.button, title: "Last", selected: false, list: pinned, nodeID: "456")
        XCTAssertEqual(nav.target(in: [row(2), shifted, moved], pinned: false)?.button, shifted.button)
        XCTAssertNil(nav.target(in: [row(2), replaced, moved], pinned: false))
        XCTAssertNil(nav.target(in: [original, shifted, moved], pinned: false))
        XCTAssertNil(nav.target(in: [row(3, name: "Last"), moved], pinned: false))
    }

    func testPinFromRecentsNeverPlansASidebarPress() {
        let recents = [row(3, selected: true, recent: true), row(4, recent: true)]
        XCTAssertNil(plan(recents, pinned: false))
        XCTAssertNil(plan([row(1), row(2)] + recents, pinned: false))
    }

    func testNeverPicksAnotherSectionWhenThereIsNoSecondPin() {
        let only = row(1, selected: true)
        XCTAssertNil(plan([only], pinned: true))
        XCTAssertNil(plan([row(5, recent: true), only, row(4, recent: true)], pinned: true))
    }

    func testCannotUseReplacedMissingUnpinnedOrRenamedTarget() throws {
        let nav = try XCTUnwrap(plan([row(1, selected: true), row(2)], pinned: true))
        let moved = row(10, selected: true, recent: true, name: "Chat 1")
        XCTAssertNil(nav.target(in: [row(2), moved], pinned: true))
        XCTAssertNil(nav.target(in: [moved], pinned: false))
        XCTAssertNil(nav.target(in: [row(20, name: "Chat 2"), moved], pinned: false))
        XCTAssertNil(nav.target(in: [row(2, name: "Renamed"), moved], pinned: false))
        XCTAssertNil(nav.target(in: [moved, row(2, recent: true)], pinned: false))
        XCTAssertNil(nav.target(in: [row(2), row(5, selected: true)], pinned: false))
        XCTAssertNil(nav.target(in: [row(2), moved, row(5, selected: true)], pinned: false))
    }

    func testNoGuessWhenThereIsNoUniqueSelection() {
        let current = row(1, selected: true)
        XCTAssertNil(plan([], pinned: true))
        XCTAssertNil(plan([row(1), row(2)], pinned: true))
        XCTAssertNil(plan([current, current, row(2)], pinned: true))
        XCTAssertNil(plan([current, row(2), row(5, name: current.title)], pinned: true))
    }

    private func plan(_ rows: [Row], pinned: Bool) -> CodexPinNavigation? {
        CodexPinNavigation.plan(window: AXUIElementCreateSystemWide(), rows: rows, pinned: pinned)
    }
}
