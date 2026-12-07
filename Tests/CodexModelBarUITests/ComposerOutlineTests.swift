import XCTest
import AppKit
import CodexModelBarCore
@testable import CodexModelBar

final class ComposerOutlineTests: XCTestCase {
    private func preferences() -> UserDefaults {
        let name = "composer-outline-test-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testSavedLookRoundTripsAndUnsetChoicesKeepDefaults() {
        let defaults = preferences()
        XCTAssertEqual(Preferences.composerOutline(in: defaults), ComposerOutlineStyle())
        let chosen = ComposerOutlineStyle(isShown: false, color: .pink, thickness: .thick, glows: false)
        Preferences.saveComposerOutline(chosen, in: defaults)
        XCTAssertEqual(Preferences.composerOutline(in: defaults), chosen)
        defaults.set("teal", forKey: "composerOutlineColor")
        XCTAssertEqual(Preferences.composerOutline(in: defaults).color, .blue)
    }

    func testMenuShowsTheCurrentLookAndSavesChanges() throws {
        let defaults = preferences()
        let outline = ComposerOutline(defaults: defaults)
        let menu = try XCTUnwrap(outline.menuItem().submenu)
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.map(\.title),
                       ["Show", "Blue", "Green", "Orange", "Pink", "Purple", "Yellow", "Thin", "Medium", "Thick", "Glow"])
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), ["Show", "Blue", "Medium", "Glow"])

        for title in ["Purple", "Thin", "Glow", "Show"] {
            let item = try XCTUnwrap(menu.items.first { $0.title == title })
            _ = (item.target as? NSObject)?.perform(item.action, with: item)
        }
        let saved = ComposerOutlineStyle(isShown: false, color: .purple, thickness: .thin, glows: false)
        XCTAssertEqual(outline.style, saved)
        XCTAssertEqual(Preferences.composerOutline(in: defaults), saved)
        XCTAssertEqual(try XCTUnwrap(outline.menuItem().submenu).items.filter { $0.state == .on }.map(\.title), ["Purple", "Thin"])
    }

    func testPanelNeverTakesClicksOrKeyboardFromCodex() {
        let panel = ComposerOutlinePanel(style: ComposerOutlineStyle())
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.isOpaque)
    }

    func testPaintedBoxFitKeepsUnknownContainersAndTextAreaFallbackUnchanged() {
        let input = CGRect(x: 1360, y: 1200, width: 713, height: 45)
        let box = CGRect(x: 1347, y: 1184, width: 739, height: 109) // Native before capture, Codex 26.1201.41126.
        let classes = ["ComposerLayoutBody-uBBf1A", "ClippedBody-DZpZgs"]
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: input, parentBounds: box, parentClasses: classes),
                       CGRect(x: 1348, y: 1185, width: 737, height: 107))
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: input, parentBounds: box, parentClasses: ["ComposerLayoutBody-newHash"]), box.insetBy(dx: 1, dy: 1))
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: input, parentBounds: box, parentClasses: []), box)
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: input, parentBounds: nil, parentClasses: classes), input)
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: input, parentBounds: input, parentClasses: classes), input)
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: input, parentBounds: .zero, parentClasses: classes), input)
    }

    func testAgentFlowCanHoldTheKeyboardOnlyWhileCodexStaysFrontmost() {
        let codexPID: pid_t = 101
        let agentFlowPID: pid_t = 202
        let otherPID: pid_t = 303
        let agentFlowPIDs: Set<pid_t> = [agentFlowPID]
        XCTAssertTrue(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: codexPID, keyboardOwnerPID: codexPID, agentFlowPIDs: agentFlowPIDs))
        XCTAssertTrue(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: codexPID, keyboardOwnerPID: agentFlowPID, agentFlowPIDs: agentFlowPIDs))
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: otherPID, keyboardOwnerPID: agentFlowPID, agentFlowPIDs: agentFlowPIDs))
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: agentFlowPID, keyboardOwnerPID: agentFlowPID, agentFlowPIDs: agentFlowPIDs))
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: codexPID, keyboardOwnerPID: otherPID, agentFlowPIDs: agentFlowPIDs))
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: codexPID, keyboardOwnerPID: agentFlowPID, agentFlowPIDs: []))
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: nil, keyboardOwnerPID: codexPID, agentFlowPIDs: agentFlowPIDs))
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: codexPID, keyboardOwnerPID: nil, agentFlowPIDs: agentFlowPIDs))
    }
}
