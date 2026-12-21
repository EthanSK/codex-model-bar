import XCTest
@testable import CodexModelBarCore

final class PaneClickFocusTests: XCTestCase {
    private let window = CGRect(x: 0, y: 0, width: 1200, height: 900)
    private let main = CGRect(x: 0, y: 40, width: 700, height: 850)
    private let side = CGRect(x: 700, y: 40, width: 500, height: 850)

    func testOriginalOnePointGeometryAllowanceAcceptsFractionalPaneRoundingOnly() {
        for offset: CGFloat in [-1, -0.5, 0] {
            let rounded = CGRect(x: offset, y: 40, width: 700, height: 850)
            XCTAssertEqual(PaneClickFocus.plan(click: body(rounded, pane: "main"), focus: editor(side, pane: "side"), point: CGPoint(x: 300, y: 300))?.pane, "main")
        }
        XCTAssertNil(PaneClickFocus.plan(click: body(main.offsetBy(dx: -1.01, dy: 0), pane: "main"), focus: editor(side, pane: "side"), point: CGPoint(x: 300, y: 300)))
        XCTAssertTrue(PaneClickFocus.isInside(window.insetBy(dx: -1, dy: -1), outer: window))
        XCTAssertFalse(PaneClickFocus.isInside(window.insetBy(dx: -1.01, dy: 0), outer: window))
        XCTAssertFalse(PaneClickFocus.isInside(CGRect(x: 10, y: 10, width: 0, height: 20), outer: window))
        XCTAssertFalse(PaneClickFocus.isInside(CGRect(x: 10, y: 10, width: 20, height: -1), outer: window))
    }

    func testMeasuredMainBodyClickChoosesMainEvenWhenSideInputRetainsFocus() {
        let result = PaneClickFocus.plan(click: body(main, pane: "main"), focus: editor(side, pane: "side"), point: CGPoint(x: 300, y: 300))
        XCTAssertEqual(result?.pane, "main")
        XCTAssertEqual(result?.frame, main)
    }

    func testMeasuredSideBodyChoosesSideEvenWhenMainInputRetainsFocus() {
        let result = PaneClickFocus.plan(click: body(side, pane: "side"), focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300))
        XCTAssertEqual(result?.pane, "side")
    }

    func testSameComposerBodyClickStillPlansFocusRenewal() {
        XCTAssertNotNil(PaneClickFocus.plan(click: body(main, pane: "main"), focus: editor(main, pane: "main"), point: CGPoint(x: 300, y: 300)))
    }

    func testSideScopeWinsOverOuterMainLandmark() {
        var path = body(side, pane: "side")
        path.nodes.append(.init(role: "AXGroup", subrole: "AXLandmarkMain"))
        XCTAssertEqual(path.pane, "side")
    }

    func testButtonsLinksAndDirectDraftClicksKeepTheirBehaviour() {
        for role in ["AXButton", "AXLink", "AXTextArea", "AXTextField", "AXComboBox", "AXMenuItem", "AXCheckBox", "AXSlider", "AXPopUpButton"] {
            var click = body(main, pane: "main")
            click.nodes[0].role = role
            XCTAssertNil(PaneClickFocus.plan(click: click, focus: editor(main, pane: "main"), point: CGPoint(x: 300, y: 300)), role)
        }
    }

    func testDirectInputClickIsNotResetEvenWhenHitLeafIsText() {
        var click = body(main, pane: "main")
        click.nodes.insert(.init(role: "AXTextArea"), at: 1)
        XCTAssertNil(PaneClickFocus.plan(click: click, focus: editor(main, pane: "main"), point: CGPoint(x: 300, y: 830)))
    }

    func testSidebarWithNoConversationCannotBorrowMainLandmark() {
        let sidebar = PaneClickFocus.Path(nodes: [.init(role: "AXStaticText"), .init(role: "AXGroup", subrole: "AXLandmarkMain")], window: 1, windowFrame: window)
        XCTAssertNil(PaneClickFocus.plan(click: sidebar, focus: editor(main, pane: "main"), point: CGPoint(x: 30, y: 300)))
    }

    func testDifferentWindowAndMovedWindowAreRejected() {
        var focus = editor(main, pane: "main")
        focus.window = 2
        XCTAssertNil(PaneClickFocus.plan(click: body(main, pane: "main"), focus: focus, point: CGPoint(x: 300, y: 300)))
        focus.window = 1; focus.windowFrame.origin.x = 5
        XCTAssertNil(PaneClickFocus.plan(click: body(main, pane: "main"), focus: focus, point: CGPoint(x: 300, y: 300)))
    }

    func testChangedFocusAndUnknownWindowAreRejected() {
        var focus = editor(main, pane: "main")
        focus.isStable = false
        XCTAssertNil(PaneClickFocus.plan(click: body(main, pane: "main"), focus: focus, point: CGPoint(x: 300, y: 300)))
        focus.isStable = true; focus.window = 0
        XCTAssertNil(PaneClickFocus.plan(click: body(main, pane: "main"), focus: focus, point: CGPoint(x: 300, y: 300)))
    }

    /// pane_model.py classify/usable_path and test_ax_reader.py: an unusable click read (an ancestor cycle) never plans, while the later fresh lookup keeps its allowance because the click already proved that Conversation. — Claude Opus 5.5
    func testUnusableClickReadNeverPlansButFreshLookupKeepsItsAllowance() throws {
        var click = body(side, pane: "side")
        click.isStable = false
        XCTAssertNil(PaneClickFocus.plan(click: click, focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300)))
        let plan = try XCTUnwrap(PaneClickFocus.plan(click: body(side, pane: "side"), focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300)))
        var fresh = body(side, pane: "side")
        fresh.isStable = false
        XCTAssertEqual(fresh.conversationIndex(matching: plan, window: 1), 1)
    }

    func testCoarseHitNeedsFreshFocusedConversationContainingThePoint() {
        let click = PaneClickFocus.Path(nodes: [.init(role: "AXWindow", frame: window)], window: 1, windowFrame: window)
        var focus = body(main, pane: "main")
        focus.nodes.removeFirst()
        focus.nodes[0].isEditable = false
        focus.nodes[0].isFocused = true
        XCTAssertTrue(PaneClickFocus.plan(click: click, focus: focus, point: CGPoint(x: 300, y: 300))?.usesFocusedConversation == true)
        XCTAssertNil(PaneClickFocus.plan(click: click, focus: focus, point: CGPoint(x: 800, y: 300)))
        XCTAssertNil(PaneClickFocus.plan(click: click, focus: editor(main, pane: "main"), point: CGPoint(x: 300, y: 300)))
        for unprovenFocus: Bool? in [false, nil] {
            focus.nodes[0].isFocused = unprovenFocus
            XCTAssertNil(PaneClickFocus.plan(click: click, focus: focus, point: CGPoint(x: 300, y: 300)))
        }
    }

    /// The native 8 December capture returned a 1280×720 empty layer before returning real main-pane text, although the window was 1957×1195. Re-reading must not grant that stale layer the focused-Conversation fallback. Found by Claude Fable 5.2. Fixed by GPT-6.1 Sol. — GPT-6.1 Sol
    func testStaleRendererSizedContainerRetestsWithoutGainingPaneAuthority() throws {
        let capturedWindow = CGRect(x: 59, y: 52, width: 1957, height: 1195)
        let capturedMain = CGRect(x: 429, y: 98, width: 743, height: 1149)
        let stale = PaneClickFocus.Path(nodes: [
            .init(role: "AXGroup", subrole: "AXEmptyGroup", frame: CGRect(x: 59, y: 52, width: 1280, height: 720)),
            .init(role: "AXGroup", subrole: "AXEmptyGroup"), .init(role: "AXWebArea"),
            .init(role: "AXWindow", frame: capturedWindow)
        ], window: 1, windowFrame: capturedWindow)
        XCTAssertTrue(stale.needsHitRetest)
        XCTAssertFalse(stale.isCoarseHit)
        XCTAssertNil(stale.pane)

        var focus = body(capturedMain, pane: "main")
        focus.windowFrame = capturedWindow
        focus.nodes.removeFirst()
        focus.nodes[0].isFocused = true
        focus.nodes[0].isEditable = false
        let point = CGPoint(x: 511, y: 545)
        XCTAssertNil(PaneClickFocus.plan(click: stale, focus: focus, point: point))

        var freshText = body(capturedMain, pane: "main")
        freshText.windowFrame = capturedWindow
        XCTAssertFalse(freshText.needsHitRetest)
        let plan = try XCTUnwrap(PaneClickFocus.plan(click: freshText, focus: focus, point: point))
        XCTAssertEqual(plan.pane, "main")
        XCTAssertEqual(plan.frame, capturedMain)
        XCTAssertFalse(plan.usesFocusedConversation)
    }

    func testNeutralRetestsKeepTheOriginalFullWindowFallbackNarrow() {
        for role in ["AXGroup", "AXWindow", "AXWebArea", "AXScrollArea"] {
            var hit = PaneClickFocus.Path(nodes: [.init(role: role, frame: window)], window: 1, windowFrame: window)
            XCTAssertTrue(hit.needsHitRetest, role)
            XCTAssertTrue(hit.isCoarseHit, role)
            hit.nodes[0].frame = window.insetBy(dx: 10, dy: 10)
            XCTAssertTrue(hit.needsHitRetest, role)
            XCTAssertFalse(hit.isCoarseHit, role)
            XCTAssertNil(PaneClickFocus.plan(click: hit, focus: editor(main, pane: "main"), point: CGPoint(x: 300, y: 300)))
        }
    }

    func testConfirmedConversationAndInteractiveAncestryDoNotRetest() {
        XCTAssertFalse(body(main, pane: "main").needsHitRetest)
        for role in ["AXButton", "AXLink", "AXTextArea", "AXTextField", "AXComboBox", "AXMenuItem", "AXCheckBox", "AXSlider", "AXPopUpButton"] {
            let hit = PaneClickFocus.Path(nodes: [.init(role: "AXGroup", frame: window), .init(role: role)], window: 1, windowFrame: window)
            XCTAssertFalse(hit.needsHitRetest, role)
            XCTAssertFalse(hit.isCoarseHit, role)
        }
    }

    func testRetestingAnUnknownContainerNeverMakesItAPane() {
        let hit = PaneClickFocus.Path(nodes: [.init(role: "AXGroup", frame: window.insetBy(dx: 10, dy: 10))], window: 1, windowFrame: window)
        XCTAssertTrue(hit.needsHitRetest)
        XCTAssertNil(PaneClickFocus.plan(click: hit, focus: editor(main, pane: "main"), point: CGPoint(x: 300, y: 300)))
        XCTAssertNil(PaneClickFocus.plan(click: hit, focus: editor(side, pane: "side"), point: CGPoint(x: 800, y: 300)))
    }

    func testUnknownSidePanelNeverUsesGeometryToGuess() {
        var click = body(side, pane: "side")
        click.nodes[2].identifier = "some-other-panel"
        XCTAssertNil(PaneClickFocus.plan(click: click, focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300)))
    }

    func testPlainAndModifierOnlyClicksHaveNoHighlightWait() {
        XCTAssertEqual(PaneClickFocus.highlightDelay(clickCount: 1, dragPoints: 0, hasActiveFlow: false), 0)
        XCTAssertEqual(PaneClickFocus.highlightDelay(clickCount: 1, dragPoints: 4, hasActiveFlow: true), 0)
    }

    func testDoubleTripleAndDraggedHighlightsProtectActionsAndIdleDictation() {
        for (count, distance): (Int, CGFloat) in [(2, 0), (3, 0), (1, 4.1)] {
            XCTAssertEqual(PaneClickFocus.highlightDelay(clickCount: count, dragPoints: distance, hasActiveFlow: true), 1)
            XCTAssertEqual(PaneClickFocus.highlightDelay(clickCount: count, dragPoints: distance, hasActiveFlow: false), 1.5)
        }
    }

    func testStopBeforeQueuedAXWorkInvalidatesItsCapturedHighlight() {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.recordingStarted)
        let admitted = flow.stopRevision
        flow.receive(.recordingStopped)
        XCTAssertFalse(flow.permitsHighlight(capturedStopRevision: admitted))
    }

    func testTypingReturnOffDuringInitialSamplingBecomesTheAdmissionBaseline() {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.typingStarted)
        flow.receive(.typingStopped) // A microphone transition can turn keyboard return off without ending composition.
        XCTAssertTrue(flow.permitsHighlight(capturedStopRevision: nil))
        let admitted = flow.stopRevision // The old helper captures its epoch only after the initial AX samples/retests.
        XCTAssertTrue(flow.permitsHighlight(capturedStopRevision: admitted))
        flow.receive(.typingStarted)
        XCTAssertTrue(flow.permitsHighlight(capturedStopRevision: admitted))
        flow.receive(.typingStopped)
        XCTAssertFalse(flow.permitsHighlight(capturedStopRevision: admitted))
    }

    func testOtherPaneHighlightWhileTypingReturnIsOnStillTargetsThatPaneAfterAllowance() throws {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.typingStarted)
        let plan = try XCTUnwrap(PaneClickFocus.plan(click: body(side, pane: "side"), focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300)))
        XCTAssertEqual(plan.pane, "side")
        XCTAssertEqual(PaneClickFocus.highlightDelay(clickCount: 2, dragPoints: 0, hasActiveFlow: flow.isActive), 1)
        XCTAssertNil(editor(main, pane: "main").conversationIndex(matching: plan, window: 1))
        var fresh = body(side, pane: "side") // A new ancestry may have a different leaf/wrapper; the measured pane and native window must still match.
        fresh.nodes.insert(.init(role: "AXGroup"), at: 0)
        XCTAssertEqual(fresh.conversationIndex(matching: plan, window: 1), 2)
        XCTAssertTrue(flow.permitsHighlight(capturedStopRevision: flow.stopRevision))
    }

    func testFreshConversationRejectsAChangedWindowPaneOrMeasuredFrame() throws {
        let plan = try XCTUnwrap(PaneClickFocus.plan(click: body(side, pane: "side"), focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300)))
        XCTAssertNil(body(side, pane: "side").conversationIndex(matching: plan, window: 2))
        XCTAssertNil(body(side, pane: "main").conversationIndex(matching: plan, window: 1))
        let moved = side.offsetBy(dx: 5, dy: 0)
        XCTAssertNil(body(moved, pane: "side").conversationIndex(matching: plan, window: 1))
    }

    func testFreshPartialAncestryCanUseTheConversationAlreadyProvenByTheClick() throws {
        let plan = try XCTUnwrap(PaneClickFocus.plan(click: body(side, pane: "side"), focus: editor(main, pane: "main"), point: CGPoint(x: 800, y: 300)))
        var partial = body(side, pane: "side")
        partial.nodes.removeLast() // The fresh AX walk can reach Conversation but lose its outer TabPanel marker.
        XCTAssertNil(partial.pane)
        XCTAssertEqual(partial.conversationIndex(matching: plan, window: 1), 1)
        XCTAssertNil(partial.conversationIndex(matching: plan, window: 2))
        partial.nodes[1].frame = main
        XCTAssertNil(partial.conversationIndex(matching: plan, window: 1))
    }

    func testStopDuringVerificationOrHoldCannotBeRevivedByLaterStart() {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.typingStarted)
        let admitted = flow.stopRevision
        flow.receive(.typingStopped)
        flow.receive(.typingStarted)
        XCTAssertFalse(flow.permitsHighlight(capturedStopRevision: admitted))
    }

    func testSameSessionRecordingAndTypingStartsKeepTheCapturedHighlight() {
        var flow = PaneClickFocus.FlowActivity()
        let admitted = flow.stopRevision
        flow.receive(.recordingStarted)
        flow.receive(.typingStarted)
        XCTAssertTrue(flow.permitsHighlight(capturedStopRevision: admitted))
        XCTAssertEqual(flow.epoch, 2)
        XCTAssertTrue(flow.isActive)
    }

    func testFlowRelaunchInvalidatesPriorHighlights() {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.recordingStarted)
        let admitted = flow.stopRevision
        flow.reset()
        XCTAssertFalse(flow.isActive)
        XCTAssertFalse(flow.permitsHighlight(capturedStopRevision: admitted))
    }

    // The stall cases from Agent Flow's test_mouse_monitor.py (54–105), ported with ClickHealth. — Claude Opus 5.5
    func testEnabledButSilentListenerIsStalledAfterTheNextHealthCheck() {
        var health = started()
        XCTAssertFalse(health.isStalled(systemCount: 101))
        XCTAssertTrue(health.isStalled(systemCount: 101))
    }

    func testIdleWithoutSystemClicksIsNotAStall() {
        var health = started()
        for _ in 0..<10 { XCTAssertFalse(health.isStalled(systemCount: 100)) }
    }

    func testDelayedCallbackCancelsSuspectedStall() {
        var health = started()
        XCTAssertFalse(health.isStalled(systemCount: 101))
        health.receivedMouseDown()
        XCTAssertFalse(health.isStalled(systemCount: 101))
        XCTAssertFalse(health.isStalled(systemCount: 101))
    }

    func testNormalCallbacksKeepListenerHealthy() {
        var health = started()
        for count: UInt32 in [101, 105, 110] {
            health.receivedMouseDown()
            XCTAssertFalse(health.isStalled(systemCount: count))
        }
    }

    func testSystemCounterResetDoesNotReconnect() {
        var health = started()
        XCTAssertFalse(health.isStalled(systemCount: 101))
        XCTAssertFalse(health.isStalled(systemCount: 0))
        XCTAssertFalse(health.isStalled(systemCount: 0))
    }

    func testRestartOrReenableForgetsClicksMissedBefore() {
        var health = started()
        XCTAssertFalse(health.isStalled(systemCount: 101))
        health.restart(systemCount: 101)
        XCTAssertFalse(health.isStalled(systemCount: 101))
        XCTAssertFalse(health.isStalled(systemCount: 101))
    }

    func testClosedListenerHasNoStallEvidence() {
        var health = started()
        health.forget()
        XCTAssertFalse(health.isStalled(systemCount: 101))
        XCTAssertFalse(health.isStalled(systemCount: 101))
    }

    private func started() -> PaneClickFocus.ClickHealth {
        var health = PaneClickFocus.ClickHealth()
        health.restart(systemCount: 100)
        return health
    }

    private func body(_ frame: CGRect, pane: String) -> PaneClickFocus.Path {
        .init(nodes: [.init(role: "AXStaticText"), .init(role: "AXGroup", subrole: "AXLandmarkRegion", frame: frame, isConversation: true),
                      pane == "main" ? .init(role: "AXGroup", subrole: "AXLandmarkMain")
                        : .init(role: "AXTabPanel", identifier: "app-shell-tab-panel-app-shell-tab:12")], window: 1, windowFrame: window)
    }

    private func editor(_ frame: CGRect, pane: String) -> PaneClickFocus.Path {
        var path = body(frame, pane: pane)
        path.nodes[0] = .init(role: "AXTextArea", frame: CGRect(x: frame.minX + 20, y: 800, width: frame.width - 40, height: 70), isEditable: true, isFocused: true)
        return path
    }
}
