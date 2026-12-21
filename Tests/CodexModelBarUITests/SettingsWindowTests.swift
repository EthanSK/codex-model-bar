import AppKit
import SwiftUI
import XCTest
@testable import CodexModelBar
import CodexModelBarCore

@MainActor final class SettingsWindowTests: XCTestCase {
    func testSettingsReturnsFocusOnlyToSameVisibleOrigin() {
        let frame = CGRect(x: 0, y: 0, width: 880, height: 720)
        var state = CodexWindowTracker.Snapshot(codexPID: 42, windowFrame: frame, codexIsFrontmost: true,
            taskWindows: [.init(id: 12, bounds: frame, frame: frame, isMostlyCovered: false)], focusedWindowID: 12)
        func matches() -> Bool { state.matchesSettingsOrigin(pid: 42, windowID: 12) }
        XCTAssertTrue(matches())
        state.codexIsFrontmost = false
        XCTAssertFalse(matches())
        state.toolbarContextIsActive = true
        XCTAssertTrue(matches())
        state.codexPID = 43
        XCTAssertFalse(matches())
        state.codexPID = 42
        state.focusedWindowID = 13
        XCTAssertFalse(matches())
        state.focusedWindowID = 12
        state.taskWindows[0].isMostlyCovered = true
        XCTAssertFalse(matches())
        state.taskWindows.removeAll()
        XCTAssertFalse(matches())
    }

    func testSettingsCloseReturnIsOneShotAndStopsOnOtherActivity() throws {
        let model = ModelBarSettingsModel(read: { .init() }, perform: { _ in XCTFail("Unexpected action") })
        let controller = ModelBarSettingsWindowController(settings: model, autosaveName: nil)
        let window = try XCTUnwrap(controller.window)
        var count = 0
        controller.returnOnClose = { count += 1 }
        controller.finishClose(stillOwnsFocus: true)
        controller.finishClose(stillOwnsFocus: true)
        XCTAssertEqual(count, 1)
        controller.returnOnClose = { count += 1 }
        controller.finishClose(stillOwnsFocus: false)
        controller.finishClose(stillOwnsFocus: true)
        controller.returnOnClose = { count += 1 }
        controller.windowDidMiniaturize(Notification(name: NSWindow.didMiniaturizeNotification, object: window))
        controller.finishClose(stillOwnsFocus: true)
        XCTAssertEqual(count, 1)
    }

    /// Exercise actual close admission, including when AppKit delivers the key directly
    /// to the Settings window. The two Dvorak–QWERTY ⌘ pairs are from local macOS
    /// translation with and without Command, independent of the test Mac's layout. — GPT-6.3 Astra
    func testSettingsCommandWReachesNativeCloseThroughBothDispatchPaths() throws {
        final class CloseProbe: NSObject, NSWindowDelegate {
            var attempts = 0
            func windowShouldClose(_ sender: NSWindow) -> Bool {
                attempts += 1
                return false
            }
        }
        let model = ModelBarSettingsModel(read: { .init() }, perform: { _ in XCTFail("Unexpected action") })
        let controller = ModelBarSettingsWindowController(settings: model, autosaveName: nil)
        let window = try XCTUnwrap(controller.window)
        let probe = CloseProbe()
        window.delegate = probe
        defer { window.delegate = nil }
        func key(_ flags: NSEvent.ModifierFlags, _ text: String, unmodified: String, code: UInt16 = 13) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text,
                charactersIgnoringModifiers: unmodified, isARepeat: false, keyCode: code))
        }
        XCTAssertTrue(window.performKeyEquivalent(with: try key(.command, "w", unmodified: "w")))
        XCTAssertEqual(probe.attempts, 1)
        window.sendEvent(try key(.command, "w", unmodified: ","))
        XCTAssertEqual(probe.attempts, 2, "Dvorak–QWERTY ⌘W must close Settings")
        XCTAssertTrue(window.performKeyEquivalent(with: try key([.command, .capsLock], "W", unmodified: ",")))
        XCTAssertEqual(probe.attempts, 3)
        XCTAssertFalse(window.performKeyEquivalent(with: try key(.command, ",", unmodified: "w", code: 43)))
        for flags: NSEvent.ModifierFlags in [[], .shift, [.command, .shift], [.command, .control], [.command, .option]] {
            window.sendEvent(try key(flags, "w", unmodified: "w"))
        }
        XCTAssertEqual(probe.attempts, 3, "Leave ⌘, and other shortcuts alone")
    }

    /// Exercise the menu actually used by BarView against every row rendered by the window.
    /// Even a new submenu must resolve to a real control. Settings itself just opens this window. — GPT-6.3 Astra
    func testEveryRightClickCommandIsInSettings() throws {
        let app = AppController()
        let models = [CodexModel(id: "visible-id", displayName: "Example"), CodexModel(id: "hidden-id", displayName: "Hidden", hidden: true)]
        let snapshot = ModelBarSettingsSnapshot(models: models)
        let menu = app.makeMenu(for: 42, models: models)
        let groups = SettingsPage.allCases.flatMap(\.groups)
        XCTAssertEqual(Set(groups), Set(SettingsPage.Group.allCases))
        let rows = groups.flatMap { snapshot.rows(in: $0) }
        XCTAssertEqual(Set(rows).count, rows.count)
        XCTAssertFalse(rows.contains(.model(id: "hidden-id", title: "Hidden")))
        XCTAssertTrue(rows.contains(.model(id: "visible-id", title: "Example")))
        XCTAssertEqual(menu.items.first?.title, SettingsPage.Group.app.title)
        XCTAssertEqual(menu.items.first?.representedObject as? CGWindowID, 42)
        XCTAssertTrue(rows.contains(.showToolbar))
        XCTAssertTrue(rows.contains(.quit))
        XCTAssertTrue(rows.contains(.clickFocus))
        XCTAssertTrue(rows.contains(.selectionReturn))
        XCTAssertTrue(rows.contains(.outline))
        XCTAssertTrue(rows.contains(.glow))
        var window = Set(rows.map(\.title))
        if rows.contains(.color) { window.formUnion(ComposerOutlineStyle.Color.allCases.map(\.title)) }
        if rows.contains(.thickness) { window.formUnion(ComposerOutlineStyle.Thickness.allCases.map(\.title)) }
        if rows.contains(.selectionReturn) { window.formUnion(PaneClickFocus.SelectionReturn.allCases.map(\.title)) }
        func check(_ current: NSMenu) {
            for item in current.items where !item.isSeparatorItem {
                if let child = item.submenu { check(child); continue }
                XCTAssertNotNil(item.action)
                if item === menu.items.first || (item.title == "Settings…" && item.menu === menu) { continue }
                XCTAssertTrue(window.contains(item.title), "Missing from Settings: \(item.title)")
            }
        }
        check(menu)
        let selection = try XCTUnwrap(menu.items.first { $0.title == SettingsRow.selectionReturn.title }?.submenu)
        XCTAssertEqual(selection.items.map(\.title), PaneClickFocus.SelectionReturn.allCases.map(\.title))
        XCTAssertEqual(selection.items.filter { $0.state == .on }.map(\.title), [PaneClickFocus.SelectionReturn.initial.title])
        XCTAssertTrue(selection.items.allSatisfy { !app.validateMenuItem($0) }, "An instance without the focus lock cannot change it")
        XCTAssertFalse(app.validateMenuItem(try XCTUnwrap(menu.items.first)))
    }

    func testSelectionPreferenceIsIndependentOfAppearanceAndSurvivesReopening() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let style = ComposerOutlineStyle(isShown: false, color: .green, thickness: .thick, glows: false)
        Preferences.saveComposerOutline(style, in: defaults)
        let model = ModelBarSettingsModel(read: {
            .init(outline: Preferences.composerOutline(in: defaults), selectionReturn: Preferences.selectionReturn(in: defaults))
        }, perform: { action in
            guard case let .selectionReturn(mode) = action else { return XCTFail("Unexpected setting") }
            Preferences.saveSelectionReturn(mode, in: defaults)
        })
        XCTAssertEqual(model.snapshot.selectionReturn, .oneSecond)
        for choice in PaneClickFocus.SelectionReturn.allCases.reversed() {
            model.send(.selectionReturn(choice))
            XCTAssertEqual(model.snapshot.selectionReturn, choice)
            XCTAssertEqual(Preferences.selectionReturn(in: try XCTUnwrap(UserDefaults(suiteName: suite))), choice)
            XCTAssertEqual(model.snapshot.outline, style)
        }
        defaults.set("unknown", forKey: "composerSelectionReturn")
        model.refresh()
        XCTAssertEqual(model.snapshot.selectionReturn, .oneSecond)
    }

    func testAllPagesLayoutWithoutOpeningAWindowOrSendingAnAction() throws {
        let state = ModelBarSettingsSnapshot(models: [.init(id: "example", displayName: "Example")],
            focusesInputOnChatClick: true, hasPaneClickFocus: true, canShowToolbar: true)
        let model = ModelBarSettingsModel(read: { state }, perform: { _ in XCTFail("Opening a page must not change it") })
        for page in SettingsPage.allCases {
            for size in [NSSize(width: 730, height: 490), NSSize(width: 600, height: 370)] {
                let host = NSHostingView(rootView: ModelBarSettingsView(settings: model, initialPage: page))
                host.setFrameSize(size)
                host.layoutSubtreeIfNeeded()
                XCTAssertNil(host.window)
                XCTAssertEqual(host.frame.size, size)
                if let path = ProcessInfo.processInfo.environment["MODEL_BAR_SETTINGS_RENDER"] {
                    let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: image)
                    let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
                    try png.write(to: URL(fileURLWithPath: path).appendingPathComponent("\(page)-\(Int(size.width)).png"))
                }
            }
        }
    }

    func testCogOpensSettingsWithoutInvokingAnyChatAction() throws {
        let bar = BarView(frame: .zero)
        bar.setModels([CodexModel(id: "sol", displayName: "Sol")])
        var openings = 0
        var chatActions = 0
        bar.onOpenSettings = { openings += 1 }
        bar.onSelect = { _ in chatActions += 1 }
        bar.onSelectEffort = { _ in chatActions += 1 }
        bar.onCycleSpeed = { chatActions += 1 }
        let cog = try XCTUnwrap(bar.subviews.compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == "Settings" })
        for width: CGFloat in [bar.preferredWidth, 320, 180] {
            bar.availableWidth = width
            bar.frame.size = bar.preferredSize
            bar.layoutSubtreeIfNeeded()
            XCTAssertEqual(cog.frame.minX, 8)
            XCTAssertEqual(cog.frame.size, NSSize(width: 24, height: 24))
            XCTAssertTrue(bar.bounds.contains(cog.frame))
            cog.performClick(nil)
        }
        XCTAssertEqual(openings, 3)
        XCTAssertEqual(chatActions, 0)
        bar.setBusySpeed(true)
        XCTAssertFalse(cog.isEnabled)
        bar.setBusySpeed(false)
        XCTAssertTrue(cog.isEnabled)
    }

    func testWindowReadsCurrentOwnerWithoutWritingOnRefresh() {
        var stored = ModelBarSettingsSnapshot()
        var actions = [ModelBarSettingsAction]()
        let model = ModelBarSettingsModel(read: { stored }, perform: { actions.append($0) })
        stored.hiddenModelIDs = ["sol"]
        stored.outline.color = .purple
        model.refresh()
        XCTAssertEqual(model.snapshot.hiddenModelIDs, ["sol"])
        XCTAssertEqual(model.snapshot.outline.color, .purple)
        XCTAssertTrue(actions.isEmpty)
    }

    func testRepeatedPressChoiceSurvivesDisablingTheMainShortcutAndReopening() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let owner = ArrowScrollController(defaults: defaults)
        let model = ModelBarSettingsModel(read: {
            .init(arrowScroll: owner.enabled, followsPointer: owner.followsPointer,
                  fasterArrowHolds: owner.tiersEnabled, accelerateArrowHolds: owner.accelerates)
        }, perform: { action in
            switch action {
            case let .fasterArrowHolds(value): owner.tiersEnabled = value
            case let .accelerateArrowHolds(value): owner.accelerates = value
            case let .arrowScroll(value): owner.enabled = value
            case let .followsPointer(value): owner.followsPointer = value
            default: XCTFail("Unexpected action")
            }
        })
        XCTAssertTrue(model.snapshot.fasterArrowHolds)
        XCTAssertTrue(model.snapshot.accelerateArrowHolds)
        XCTAssertTrue(model.snapshot.followsPointer)
        model.send(.followsPointer(false))
        XCTAssertFalse(ArrowScrollController(defaults: defaults).followsPointer)
        model.send(.accelerateArrowHolds(false))
        XCTAssertTrue(model.snapshot.fasterArrowHolds)
        XCTAssertFalse(ArrowScrollController(defaults: defaults).accelerates)
        model.send(.accelerateArrowHolds(true))
        model.send(.fasterArrowHolds(false))
        XCTAssertTrue(model.snapshot.accelerateArrowHolds)
        XCTAssertTrue(model.snapshot.arrowScroll)
        model.send(.arrowScroll(false))
        model.send(.arrowScroll(true))
        XCTAssertFalse(model.snapshot.followsPointer)
        model.send(.followsPointer(true))
        XCTAssertTrue(ArrowScrollController(defaults: defaults).followsPointer)
        XCTAssertFalse(model.snapshot.fasterArrowHolds)
        XCTAssertFalse(ArrowScrollController(defaults: defaults).tiersEnabled)
        model.send(.fasterArrowHolds(true))
        XCTAssertTrue(ArrowScrollController(defaults: defaults).tiersEnabled)
    }

    func testAnEditReadsBackTheOwnersActualValueAndReportsFailure() {
        struct Refused: LocalizedError { var errorDescription: String? { "Not saved" } }
        var stored = ModelBarSettingsSnapshot()
        let model = ModelBarSettingsModel(read: { stored }, perform: { action in
            switch action {
            case let .showOutline(shown): stored.outline.isShown = shown
            case .openAtLogin: throw Refused()
            default: XCTFail("Unexpected action")
            }
        })
        model.send(.showOutline(false))
        XCTAssertFalse(model.snapshot.outline.isShown)
        model.send(.openAtLogin(true))
        XCTAssertFalse(model.snapshot.opensAtLogin)
        XCTAssertEqual(model.errorMessage, "Not saved")
        model.send(.showOutline(true))
        XCTAssertTrue(model.snapshot.outline.isShown)
        XCTAssertNil(model.errorMessage)
    }

    func testSettingsWindowKeepsOneNativeWindowAndSupportsBothAppearances() throws {
        let model = ModelBarSettingsModel(read: { .init() }, perform: { _ in XCTFail("Opening settings must not write") })
        let controller = ModelBarSettingsWindowController(settings: model, autosaveName: nil)
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.canBecomeKey)
        XCTAssertEqual(window.title, "Settings")
        XCTAssertFalse(window.isReleasedWhenClosed)
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertTrue(window.styleMask.contains(.miniaturizable))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: appearance)
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertTrue(controller.window === window)
            XCTAssertNotNil(window.contentViewController)
        }
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "w",
            charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13))
        XCTAssertTrue(window.performKeyEquivalent(with: event))
    }
}
