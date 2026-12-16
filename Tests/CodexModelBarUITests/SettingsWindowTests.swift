import AppKit
import XCTest
@testable import CodexModelBar
import CodexModelBarCore

@MainActor final class SettingsWindowTests: XCTestCase {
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
