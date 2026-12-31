import XCTest
import AppKit
import QuartzCore
import CodexModelBarCore
import CodexNativeControls
@testable import CodexModelBar

final class ComposerOutlineTests: XCTestCase {
    func testFocusInterruptsTranscriptScanEvenWithAPollWaitingAndOnlyNewestReadDraws() {
        let scanStarted = expectation(description: "Background scan began")
        let delivered = expectation(description: "Most recent editor wins")
        let release = DispatchSemaphore(value: 0)
        let queue = ComposerOutline.OutlineReads<String>()
        AX.queue.async {
            scanStarted.fulfill()
            _ = release.wait(timeout: .now() + 2)
            XCTAssertTrue(AX.hasQueuedAction)
        }
        wait(for: [scanStarted], timeout: 2)
        queue.request(focusChanged: false, read: { "old timer" }) { _ in XCTFail("Stale poll") }
        for i in 0..<100 {
            queue.request(focusChanged: true, read: {
                XCTAssertTrue(i == 0 || i == 99, "Intermediate notifications must coalesce")
                return i == 99 ? "side" : "main"
            }) { value in
                XCTAssertEqual(value, "side")
                delivered.fulfill()
            }
        }
        release.signal()
        wait(for: [delivered], timeout: 2)
        XCTAssertFalse(AX.hasQueuedAction)
    }

    func testClickBehindFocusUpdateRunsFirstWithoutLosingTheOutline() {
        let queue = ComposerOutline.OutlineReads<String>()
        let delivered = expectation(description: "Focus sampled after the queued action")
        let release = DispatchSemaphore(value: 0)
        AX.queue.async { _ = release.wait(timeout: .now() + 2) }
        var focused = "main"
        queue.request(focusChanged: true, read: { focused }) { value in
            XCTAssertEqual(value, "side")
            delivered.fulfill()
        }
        AX.enqueueAction { focused = "side" }
        release.signal()
        wait(for: [delivered], timeout: 2)
    }

    func testOldWindowCannotPaintOrHideAfterReentryAndTimersNeverInterruptDiscovery() {
        let started = expectation(description: "Reading old window")
        let release = DispatchSemaphore(value: 0)
        let delivered = expectation(description: "New window")
        let queue = ComposerOutline.OutlineReads<Int>()
        queue.request(focusChanged: true, read: {
            started.fulfill()
            _ = release.wait(timeout: .now() + 2)
            return 1
        }) { _ in XCTFail("Old read survived window change") }
        wait(for: [started], timeout: 2)
        queue.request(focusChanged: true, read: { XCTFail("Queued read survived"); return 1 }) { _ in }
        queue.invalidate()
        queue.request(focusChanged: true, read: { 2 }) { window in
            XCTAssertEqual(window, 2)
            queue.request(focusChanged: false, read: { 3 }) { _ in delivered.fulfill() }
            XCTAssertFalse(AX.hasQueuedAction)
        }
        release.signal()
        wait(for: [delivered], timeout: 2)
    }

    func testTwoWindowHistoryOnlyLearnsFromActualFocusAndDiscardsClosedWindows() {
        var history = ComposerOutline.PasteHistory<String>()
        history.update(pid: 1, visible: [10, 20])
        for _ in 0..<100 {
            history.observe("side", source: .focused, in: 10)
            history.observe("main", source: .focused, in: 20)
            history.update(pid: 1, visible: [])
            history.observe("main", source: .primary, in: 10)
            history.observe("other", source: .sole, in: 20)
            history.observe("unknown", source: .remembered, in: 20)
            history.update(pid: 1, visible: [20, 10])
            XCTAssertEqual(history.input(in: 10), "side")
            XCTAssertEqual(history.input(in: 20), "main")
        }
        history.update(pid: 1, visible: [10])
        XCTAssertNil(history.input(in: 20))
        history.update(pid: 2, visible: [10])
        XCTAssertNil(history.input(in: 10))
    }

    func testReturningToAChatWithOnlyTheWholePaneFocusedKeepsTheRealPasteOrder() {
        let both = ["side", "main"]
        for (last, other) in [("side", "main"), ("main", "side")] {
            let paste = ComposerOutline.pasteTarget(live: both, focused: { _ in false },
                remembered: { $0 == last }, primary: { $0 == "main" })
            XCTAssertEqual(paste?.input, last)
            XCTAssertEqual(paste?.source, .remembered)
            let restored = ComposerOutline.pasteTarget(live: both, focused: { $0 == other },
                remembered: { $0 == last }, primary: { $0 == "main" })
            XCTAssertEqual(restored?.input, other)
            XCTAssertEqual(restored?.source, .focused)
        }
    }

    func testDetachedInputsDoNotWinAndAmbiguousFocusDoesNotGuess() {
        let both = ["new-side", "main"]
        let fresh = ComposerOutline.pasteTarget(live: both, focused: { _ in false },
            remembered: { $0 == "old-side" }, primary: { $0 == "main" })
        XCTAssertEqual(fresh?.input, "main")
        XCTAssertEqual(fresh?.source, .primary)
        XCTAssertEqual(ComposerOutline.pasteTarget(live: ["side"], focused: { _ in false },
            remembered: { _ in false }, primary: { _ in false })?.source, .sole)
        for primary in [true, false] {
            XCTAssertNil(ComposerOutline.pasteTarget(live: both, focused: { _ in false },
                remembered: { _ in false }, primary: { _ in primary }))
        }
        XCTAssertNil(ComposerOutline.pasteTarget(live: both, focused: { _ in true },
            remembered: { $0 == "main" }, primary: { $0 == "main" }))
    }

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

    func testHeightEasingNeverTrailsAWindowMovePaneSwitchOrFirstAppearance() {
        let before = CGRect(x: 100, y: 300, width: 700, height: 100)
        let grown = CGRect(x: 100, y: 250, width: 700, height: 150)
        XCTAssertTrue(ComposerOutline.animatesHeight(from: before, to: grown, sameInput: true, reduceMotion: false, style: ComposerOutlineStyle()))
        XCTAssertTrue(ComposerOutline.animatesHeight(from: grown, to: before, sameInput: true, reduceMotion: false, style: ComposerOutlineStyle()))
        XCTAssertFalse(ComposerOutline.animatesHeight(from: before, to: grown, sameInput: false, reduceMotion: false, style: ComposerOutlineStyle()))
        XCTAssertFalse(ComposerOutline.animatesHeight(from: nil, to: grown, sameInput: true, reduceMotion: false, style: ComposerOutlineStyle()))
        XCTAssertFalse(ComposerOutline.animatesHeight(from: before, to: grown, sameInput: true, reduceMotion: true, style: ComposerOutlineStyle()))
        XCTAssertFalse(ComposerOutline.animatesHeight(from: before, to: grown.offsetBy(dx: 0, dy: 10), sameInput: true, reduceMotion: false, style: ComposerOutlineStyle()))
        XCTAssertFalse(ComposerOutline.animatesHeight(from: before, to: before, sameInput: true, reduceMotion: false, style: ComposerOutlineStyle()))
        XCTAssertFalse(ComposerOutline.animatesHeight(from: before, to: CGRect(x: 100, y: 250, width: 650, height: 150), sameInput: true, reduceMotion: false, style: ComposerOutlineStyle()))
    }

    func testWholeChatPreviewIsDistinctFromVerifiedFocusOnTheSameInput() throws {
        let view = ComposerOutlineView(style: ComposerOutlineStyle())
        view.frame = CGRect(x: 0, y: 0, width: 740, height: 140)
        let line = try XCTUnwrap(view.layer?.sublayers?.first as? CAShapeLayer)
        for _ in 0..<30 {
            view.isPreview = true
            view.layoutSubtreeIfNeeded()
            XCTAssertNotNil(line.lineDashPattern)
            XCTAssertEqual(line.shadowOpacity, 0)
            XCTAssertLessThan(line.opacity, 1)
            view.isPreview = false
            view.layoutSubtreeIfNeeded()
            XCTAssertNil(line.lineDashPattern)
            XCTAssertEqual(line.opacity, 1)
            XCTAssertEqual(line.shadowOpacity, view.style.glows ? 1 : 0)
            XCTAssertEqual(view.layer?.sublayers?.count, 1)
        }
    }

    func testNativeHeightAnimationKeepsTheFinalStrokeAndOnlyTwoAnimations() throws {
        let view = ComposerOutlineView(style: ComposerOutlineStyle())
        view.frame = CGRect(x: 0, y: 0, width: 740, height: 140)
        view.layoutSubtreeIfNeeded()
        let original = try XCTUnwrap(view.displayedPath)
        view.outlineBounds = CGRect(x: 0, y: 0, width: 740, height: 240)
        view.layoutSubtreeIfNeeded()
        let line = try XCTUnwrap(view.layer?.sublayers?.first as? CAShapeLayer)
        let target = try XCTUnwrap(line.path)
        let started = ProcessInfo.processInfo.systemUptime
        for _ in 0..<1000 {
            view.animateHeight(from: original)
            XCTAssertEqual(Set(line.animationKeys() ?? []), ["path", "shadowPath"])
        }
        print("outline-animation enqueue-us-per-transition=\((ProcessInfo.processInfo.systemUptime - started) * 1000) samples=1000 (layer fixture; excludes WindowServer/GPU rendering)")
        let animation = try XCTUnwrap(line.animation(forKey: "path") as? CABasicAnimation)
        XCTAssertEqual(animation.duration, 0.18)
        XCTAssertEqual((animation.toValue as! CGPath).boundingBoxOfPath, target.boundingBoxOfPath)
        XCTAssertEqual(line.lineWidth, ComposerOutlineStyle.Thickness.medium.width)
        XCTAssertEqual(view.layer?.sublayers?.count, 1)
        view.cancelTransition()
        XCTAssertNil(line.animationKeys())
        XCTAssertEqual(line.path?.boundingBoxOfPath, target.boundingBoxOfPath)
    }

    func testPillThresholdSnapsInsteadOfInterpolatingDifferentGlowPaths() {
        for thickness in ComposerOutlineStyle.Thickness.allCases {
            let style = ComposerOutlineStyle(thickness: thickness)
            let normal = CGRect(x: 100, y: 100, width: 700, height: 100)
            for height: CGFloat in [20, 48, 49, 120, 600] {
                let next = CGRect(x: 100, y: 200 - height, width: 700, height: height)
                XCTAssertEqual(ComposerOutline.animatesHeight(from: normal, to: next, sameInput: true, reduceMotion: false, style: style), height > 48)
            }
        }
    }

    func testPaintedBoxFitKeepsUnknownContainersAndTextAreaFallbackUnchanged() {
        XCTAssertTrue(CodexComposerFocus.isKnownComposerContainer(["ComposerLayoutBody-newHash"]))
        XCTAssertFalse(CodexComposerFocus.isKnownComposerContainer(["QuestionCard", "ComposerLayoutBody"]))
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

    func testOutlineFollowsTheVisibleBodyThroughWrappingScrollingResizeAndDeletion() {
        let classes = ["ComposerLayoutBody-layout", "ClippedBody-decoration"]
        // Main and narrower side input. Each tuple is (width, text height, visible text height, scroll offset).
        for width: CGFloat in [739, 383] {
            let states: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (width, 45, 45, 0), (width, 90, 90, 0), (width, 180, 180, 0),
                (width, 210, 189, 21), (width, 405, 180, 225), (width, 1800, 180, 1620),
                (width, 1800, 180, 810), (width, 1800, 180, 0),
                (width - 90, 2160, 135, 2025), (width, 1800, 270, 940),
                (width, 270, 270, 0), (width, 90, 90, 0), (width, 45, 45, 0)
            ]
            for (w, textHeight, visibleHeight, scroll) in states {
                let box = CGRect(x: 240, y: 900 - visibleHeight, width: w, height: visibleHeight + 64)
                let editor = CGRect(x: 253, y: box.minY + 16 - scroll, width: w - 26, height: textHeight)
                let target = ComposerOutline.visibleComposerBounds(inputBounds: editor, parentBounds: box, parentClasses: classes)
                XCTAssertEqual(target, box.insetBy(dx: 1, dy: 1), "text=\(textHeight) scroll=\(scroll)")
            }
        }
    }

    func testScrollWrappersOnlyResolveToTheKnownBody() {
        let body = ["ComposerLayoutBody-current"]
        let wrapper = ["ComposerLayoutInput-current"]
        let scroll = ["Frame-current", "Multiline-current", "overflow-y-auto"]
        func container(_ path: [[String]]) -> Int? {
            ComposerOutline.outlineContainer(of: -1, parent: { $0 + 1 < path.count ? $0 + 1 : nil },
                                              classes: { path[$0] })?.element
        }
        XCTAssertNil(container([]))
        XCTAssertEqual(container([body]), 0)
        XCTAssertEqual(container([scroll, body]), 1)
        XCTAssertEqual(container([wrapper, body]), 1)
        XCTAssertEqual(container([scroll, wrapper, body]), 2)
        XCTAssertEqual(container([scroll, wrapper]), 0)
        XCTAssertEqual(container([scroll, ["Conversation"], body]), 0)
        XCTAssertEqual(container([["overflow-y-auto"], body]), 0)
    }

    func testFirstWindowWithOnlyAnEditorFocusFlagAndScrollFrame() {
        let nodes = ["window": ["web"], "web": ["body"], "body": ["frame"], "frame": ["input"]]
        let parents = ["input": "frame", "frame": "body", "body": "web", "web": "window"]
        let classes = ["frame": ["Frame-current", "overflow-y-auto"], "body": ["ComposerLayoutBody-current"]]
        let locator = ComposerLocator<String>(children: { nodes[$0] ?? [] }, parent: { parents[$0] },
            isTextArea: { $0 == "input" }, isModelButton: { _ in false }, equals: ==,
            hasKeyboardFocus: { $0 == "input" }, isWebArea: { $0 == "web" })
        var displayed: String?
        let action = locator.locate(in: "window", focused: nil, previousComposer: nil) { input in
            let container = ComposerOutline.outlineContainer(of: input, parent: { parents[$0] }, classes: { classes[$0] ?? [] })
            guard CodexComposerFocus.isKnownComposerContainer(container?.classes ?? []) else { return }
            displayed = locator.focusedInput(in: "window", focused: input, hasComposerContainerProof: true)
        }
        XCTAssertEqual(displayed, "input")
        XCTAssertNil(action, "Drawing the ring must not authorise a model action")
    }

    func testOversizeEditorDoesNotAdoptAnUnrelatedOrStaleParent() {
        let box = CGRect(x: 100, y: 500, width: 400, height: 200)
        let editor = CGRect(x: 112, y: 100, width: 376, height: 600)
        let known = ["ComposerLayoutBody-example"]
        let fullWidth = CGRect(x: 100, y: 100, width: 400, height: 600)
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: fullWidth, parentBounds: box, parentClasses: known), box)
        for other in [box.offsetBy(dx: 20, dy: 0), box.offsetBy(dx: 0, dy: 200), .zero] {
            XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: editor, parentBounds: other, parentClasses: known), editor)
        }
        XCTAssertEqual(ComposerOutline.visibleComposerBounds(inputBounds: editor, parentBounds: box, parentClasses: ["ScrollView"]), editor)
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
        XCTAssertTrue(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: codexPID, keyboardOwnerPID: nil, agentFlowPIDs: agentFlowPIDs), "A missing system property permits display only after the exact input's positive AXFocused check")
        XCTAssertFalse(ComposerOutline.hasOutlineKeyboardContext(codexPID: codexPID, frontmostPID: otherPID, keyboardOwnerPID: nil, agentFlowPIDs: agentFlowPIDs))
    }
}
