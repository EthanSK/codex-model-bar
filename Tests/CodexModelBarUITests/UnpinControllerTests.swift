import AppKit
import CodexNativeControls
import XCTest
@testable import CodexModelBar

@MainActor final class UnpinControllerTests: XCTestCase {
    func testOnlyMouseBuildsWithTheirOwnNavigationSuppressTheSwitch() {
        for build in [532, 541, 552, 553] {
            XCTAssertFalse(UnpinController.mouseNavigatesAfterUnpin(build: build), "Mouse build \(build)")
        }
        for build in 542...551 {
            XCTAssertTrue(UnpinController.mouseNavigatesAfterUnpin(build: build), "Mouse build \(build)")
        }
        XCTAssertFalse(UnpinController.legacySender(0))
        XCTAssertFalse(UnpinController.legacySender(getpid()))
    }

    func testExactShortcutOnly() {
        let chord: CGEventFlags = [.maskCommand, .maskAlternate]
        XCTAssertTrue(UnpinController.isToggle(key: 35, flags: chord, repeating: false))
        XCTAssertTrue(UnpinController.isToggle(key: 35, flags: chord.union(.maskAlphaShift), repeating: false))
        XCTAssertFalse(UnpinController.isToggle(key: 35, flags: chord, repeating: true))
        XCTAssertFalse(UnpinController.isToggle(key: 35, flags: chord.union(.maskShift), repeating: false))
        XCTAssertFalse(UnpinController.isToggle(key: 35, flags: .maskCommand, repeating: false))
        XCTAssertFalse(UnpinController.isToggle(key: 34, flags: chord, repeating: false))
    }

    func testMenuAndSettingsShareOneSavedChoice() async throws {
        let suite = "UnpinTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppController(unpin: UnpinController(defaults: defaults))
        let settings = ModelBarSettingsModel(read: app.settingsSnapshot, perform: app.performSettingsAction)
        func item() throws -> NSMenuItem {
            try XCTUnwrap(app.makeMenu(for: 7, models: []).item(withTitle: SettingsRow.unpin.title))
        }
        XCTAssertTrue(settings.snapshot.opensPreviousChat)
        settings.send(.openPreviousChat(false))
        XCTAssertFalse(settings.snapshot.opensPreviousChat)
        let control = try item()
        XCTAssertEqual(control.state, .off)
        XCTAssertTrue(NSApplication.shared.sendAction(try XCTUnwrap(control.action), to: app, from: control))
        settings.refresh()
        XCTAssertTrue(settings.snapshot.opensPreviousChat)
        XCTAssertEqual(try item().state, .on)
        XCTAssertTrue(UnpinController(defaults: defaults).isEnabled)
    }

    func testOptOutAndReopen() throws {
        let name = "UnpinTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let controller = UnpinController(defaults: defaults)
        XCTAssertTrue(controller.isEnabled)
        controller.setEnabled(false)
        XCTAssertFalse(UnpinController(defaults: defaults).isEnabled)
        controller.attach(pid: getpid(), window: 1)
        XCTAssertFalse(controller.isListening)
        controller.setEnabled(true)
        XCTAssertTrue(UnpinController(defaults: defaults).isEnabled)
    }

    // Opt-in, read-only hit test at the current Unpin button. Never move
    // the pointer, change focus, select a chat or send any real shortcut.
    func testLiveSidebarHitOnly() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let x = Double(env["MODEL_BAR_TEST_BUTTON_X"] ?? ""), let y = Double(env["MODEL_BAR_TEST_BUTTON_Y"] ?? ""),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.codexBundleID).first else {
            throw XCTSkip("Needs a known visible Unpin control in Codex")
        }
        let hit = expectation(description: "Selected row has a real Unpin button")
        let pid = app.processIdentifier
        CodexAX.enqueueAction {
            XCTAssertTrue(CodexPinNavigation.isUnpinControl(pid: pid, at: CGPoint(x: x, y: y)))
            XCTAssertFalse(CodexPinNavigation.isUnpinControl(pid: pid, at: CGPoint(x: x - 80, y: y)))
            hit.fulfill()
        }
        await fulfillment(of: [hit], timeout: 3)
    }

    // Additional local integration: send events to the isolated test runner only.
    // No real Codex shortcuts, user pin writes, mouse movement or application focus.
    func testTargetedKeyClickCancellationAndReattachment() async throws {
        guard ProcessInfo.processInfo.environment["MODEL_BAR_TEST_OWN_PID"] == "1" else {
            throw XCTSkip("Requires a local process tap on the test runner")
        }
        let name = "UnpinTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let a = UUID(), b = UUID(), c = UUID()
        let before = CodexPinnedChatRoute(owner: "test", pins: [a,b,c], selected: b)
        let after = CodexPinnedChatRoute(owner: "test", pins: [a,c], selected: b)
        var opened = [UUID]()
        var reads = 0
        var complete = expectation(description: "Shortcut confirmed")
        let listener = UnpinController(defaults: defaults, read: {
            reads += 1
            if reads == 1 { return before }
            if opened.isEmpty { return after }
            return CodexPinnedChatRoute(owner: "test", pins: after.pins, selected: a)
        }, open: { target, pid in
            XCTAssertEqual(pid, getpid())
            opened.append(target)
            complete.fulfill()
            return true
        }, isUnpin: { _, point in point?.x == 77 }, foreground: { $0 == getpid() })
        defer { listener.stop() }
        for i in 1...10 {
            listener.attach(pid: getpid(), window: UInt32(i))
            XCTAssertTrue(listener.isListening)
        }
        for down in [true, false] {
            let event = try XCTUnwrap(CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 35, keyDown: down))
            event.flags = [.maskCommand, .maskAlternate]
            event.postToPid(getpid())
        }
        await fulfillment(of: [complete], timeout: 2)
        XCTAssertEqual(opened, [a])
        listener.stop()
        XCTAssertFalse(listener.isListening)
        opened.removeAll()
        reads = 0
        complete = expectation(description: "Click confirmed")
        listener.attach(pid: getpid(), window: 1)
        func click(_ x: CGFloat, _ end: CGFloat) throws {
            for (kind, location) in [(CGEventType.leftMouseDown,x), (.leftMouseUp,end)] {
                let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: kind,
                    mouseCursorPosition: CGPoint(x: location, y: 10), mouseButton: .left))
                event.postToPid(getpid())
            }
        }
        try click(38,38)
        try click(77,77)
        await fulfillment(of: [complete], timeout: 2)
        XCTAssertEqual(opened, [a])
        listener.setEnabled(false)
        XCTAssertFalse(listener.isListening)
    }
}
