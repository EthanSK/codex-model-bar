import AppKit
import XCTest
import CodexModelBarCore
@testable import CodexModelBar

final class PaneClickGestureTests: XCTestCase {
    private typealias Request = PaneClickFocusController.Request
    private let window = CGRect(x: 0, y: 0, width: 1200, height: 900)

    private func hit(_ pane: String, role: String = "AXStaticText") -> PaneClickFocus.Path {
        let frame = CGRect(x: pane == "main" ? 0 : 600, y: 40, width: 600, height: 800)
        return .init(nodes: [.init(role: role),
                             .init(role: "AXGroup", frame: frame, isConversation: true),
                             pane == "main" ? .init(role: "AXGroup", isMainContent: true)
                                : .init(role: "AXTabPanel", identifier: "app-shell-tab-panel-app-shell-tab:3")],
                     window: 7, windowFrame: window)
    }

    private func request(_ count: Int, at time: Double, pane: String = "main", drag: CGFloat = 0) -> Request {
        Request(revision: UInt(count * 2), keys: 12, pid: 42, point: CGPoint(x: pane == "main" ? 100 : 900, y: 200),
                clickCount: count, dragPoints: drag, flowStopRevision: nil, pressedAt: time)
    }

    func testMissingInitialReadRetriesOnceWithoutMovingTheDeadlineOrAcceptingAControl() {
        typealias Initial = PaneClickFocusController.InitialRead
        var attempt = Initial()
        var reads = 0
        func sample(_ value: Bool?, now: Double, current: Bool = true) -> Bool? {
            attempt.sample(started: 10, now: { now }, retryIfCurrent: { current }) {
                reads += 1
                return reads.isMultiple(of: 2) ? true : value
            }
        }
        XCTAssertEqual(sample(nil, now: 10.32), true)
        XCTAssertEqual(reads, 2)
        XCTAssertTrue(attempt.retried)
        XCTAssertNil(sample(nil, now: 10.4))
        XCTAssertEqual(reads, 3)
        for (value, now, current) in [(Bool?.some(false), 10.32, true), (nil, 10.32, false), (nil, 10.75, true)] {
            attempt = Initial()
            reads = 0
            XCTAssertEqual(sample(value, now: now, current: current), value)
            XCTAssertEqual(reads, 1)
            XCTAssertFalse(attempt.retried)
        }
        var time = 10.32
        let late: Bool? = attempt.sample(started: 10, now: { time }, retryIfCurrent: { true }) {
            if time == 10.32 { time = 10.5; return nil }
            time = 10.76
            return true
        }
        XCTAssertNil(late)
    }

    func testInitialRetryStillNeedsTheClickedConversationInBothPanes() throws {
        for pane in ["main", "side"] {
            let click = hit(pane)
            let gesture = request(2, at: 1, pane: pane)
            var live = click
            live.nodes.removeFirst()
            live.nodes[0].isEditable = false
            live.nodes[0].isFocused = true
            var initial = PaneClickFocusController.InitialRead()
            var samples: [PaneClickFocus.Path?] = [nil, live]
            let focus = try XCTUnwrap(initial.sample(started: 1, now: { 1.32 }, retryIfCurrent: { true }) {
                samples.removeFirst()
            })
            let plan = try XCTUnwrap(PaneClickFocus.plan(click: click, focus: focus, point: gesture.point, highlight: true))
            XCTAssertTrue(PaneClickFocusController.focusedConversation(focus, plan: plan, window: click.window))
            XCTAssertFalse(PaneClickFocusController.focusedConversation(focus, plan: plan, window: 8))
            live.nodes[0].isFocused = false
            XCTAssertFalse(PaneClickFocusController.focusedConversation(live, plan: plan, window: click.window))
            let admitted = gesture.admission(hit: click, now: 1.32, doubleClickInterval: 0.4, stop: 0, active: true)
            var flow = PaneClickFocus.FlowActivity()
            flow.receive(.recordingStopped)
            XCTAssertNotNil(admitted.request.interruption(revision: gesture.revision, keys: gesture.keys, flow: flow, pressed: false))
        }
    }

    func testPrimaryFinishRetriesOnlyAnExhaustedSampleAndKeepsTheOriginalGuards() throws {
        typealias Finish = PaneClickFocusController.PrimaryFinish
        let note = Notification(name: .init(Finish.name),
                                userInfo: ["version": 1, "providerPid": 55, "uptime": 3.0, "keys": 12, "presses": 9])
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.recordingStarted)
        let original = try XCTUnwrap(Finish(note, providers: [55], last: 2, now: 3.01, startRevision: flow.startRevision))
        XCTAssertNil(Finish(note, providers: [55], last: 2, now: 3.75, startRevision: flow.startRevision))
        XCTAssertNil(original.retryAfterTimeout(now: 3.124, incomplete: true))
        XCTAssertNil(original.retryAfterTimeout(now: 3.744, incomplete: false))
        let lookupTimeout = try XCTUnwrap(original.retryAfterTimeout(now: 3.92, incomplete: false))
        XCTAssertEqual(lookupTimeout.deadline, 4.5)
        XCTAssertNil(lookupTimeout.retryAfterTimeout(now: 4.51, incomplete: false))
        XCTAssertNil(original.retryAfterTimeout(now: 4.5, incomplete: true))
        flow.receive(.recordingStopped)
        for time in [3.744, 3.75, 3.83] {
            let retry = try XCTUnwrap(original.retryAfterTimeout(now: time, incomplete: true))
            XCTAssertEqual(retry.sent, 3)
            XCTAssertEqual(retry.provider, 55)
            XCTAssertFalse(original.current(now: 4.1, presses: 9, flow: flow))
            XCTAssertTrue(retry.current(now: 4.1, presses: 9, flow: flow))
            XCTAssertFalse(retry.current(now: retry.deadline, presses: 9, flow: flow))
            XCTAssertFalse(retry.current(now: 4.5, presses: 9, flow: flow))
            XCTAssertFalse(retry.current(now: 4.1, presses: 10, flow: flow))
            XCTAssertNil(retry.retryAfterTimeout(now: 4.49, incomplete: true))
            var pending = request(1, at: 3)
            pending.finish = retry
            XCTAssertNotNil(pending.interruption(revision: 2, keys: 13, flow: flow, pressed: false))
            XCTAssertNotNil(pending.interruption(revision: 3, keys: 12, flow: flow, pressed: false))
            var replaced = flow
            replaced.receive(.recordingStarted)
            XCTAssertFalse(retry.current(now: 4.1, presses: 9, flow: replaced))
            replaced.reset()
            XCTAssertFalse(retry.current(now: 4.1, presses: 9, flow: replaced))
        }
    }

    func testPrimaryFinishAllowsUnavailableSystemLookupOnlyWithForegroundCodexProof() {
        typealias Finish = PaneClickFocusController.PrimaryFinish
        XCTAssertTrue(Finish.permitsOwner(nil, codex: 42, frontmost: true))
        XCTAssertTrue(Finish.permitsOwner(42, codex: 42, frontmost: true))
        XCTAssertFalse(Finish.permitsOwner(55, codex: 42, frontmost: true))
        for owner: pid_t? in [nil, 42, 55] {
            XCTAssertFalse(Finish.permitsOwner(owner, codex: 42, frontmost: nil))
            XCTAssertFalse(Finish.permitsOwner(owner, codex: 42, frontmost: false))
        }
    }

    func testPrimaryFinishRequiresCurrentWholeConversationInTheSamePane() throws {
        for pane in ["main", "side"] {
            var focus = hit(pane)
            XCTAssertNil(PaneClickFocus.finishPlan(focus: focus))
            focus.nodes.removeFirst()
            focus.nodes[0].isEditable = false
            focus.nodes[0].isFocused = true
            let plan = try XCTUnwrap(PaneClickFocus.finishPlan(focus: focus))
            XCTAssertEqual(plan.pane, pane)
            let input = hit(pane, role: "AXTextArea")
            XCTAssertEqual(PaneClickFocusController.confirmedAncestor(in: input, plan: plan, window: 7), 1)
            XCTAssertNil(PaneClickFocusController.confirmedAncestor(in: input, plan: plan, window: 8))
            XCTAssertNil(PaneClickFocusController.confirmedAncestor(in: hit(pane == "main" ? "side" : "main"), plan: plan, window: 7))
            for change: (inout PaneClickFocus.Path) -> Void in [
                { $0.isStable = false }, { $0.window = 0 }, { $0.nodes[0].isEditable = true },
                { $0.nodes[0].isEditable = nil }, { $0.nodes[0].isFocused = false },
                { $0.nodes[0].isConversation = false }, { $0.nodes[0].role = "AXTextArea" },
                { $0.nodes[0].frame = nil }, { $0.nodes.removeLast() }
            ] {
                var bad = focus
                change(&bad)
                XCTAssertNil(PaneClickFocus.finishPlan(focus: bad))
            }
        }
    }

    func testPrimaryFinishDoesNotReplayASelectionOrSurviveNewerInput() throws {
        typealias Finish = PaneClickFocusController.PrimaryFinish
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.recordingStarted)
        let old = flow.stopRevision
        var note = Notification(name: .init("com.ethansk.agentflow.primaryFinishing.v1"),
                                userInfo: ["version": 1, "providerPid": 55, "uptime": 3.0, "keys": 12, "presses": 9])
        func read(_ providers: [pid_t] = [55], last: Double = 2, now: Double = 3.01) -> Finish? {
            Finish(note, providers: providers, last: last, now: now, startRevision: flow.startRevision)
        }
        let fresh = try XCTUnwrap(read())
        XCTAssertNil(read([]))
        XCTAssertNil(read([55, 56]))
        XCTAssertNil(read([56]))
        XCTAssertNil(read(last: 3))
        XCTAssertNil(read(now: 2.99))
        XCTAssertNil(read(now: 4))
        note.userInfo?["keys"] = -1
        XCTAssertNil(read())
        note.userInfo = nil
        XCTAssertNil(read())
        flow.receive(.recordingStopped)
        XCTAssertFalse(flow.permitsHighlight(capturedStopRevision: old))
        XCTAssertTrue(fresh.current(now: 3.1, presses: 9, flow: flow))
        XCTAssertFalse(fresh.current(now: 3.1, presses: 10, flow: flow))
        XCTAssertFalse(fresh.current(now: 4, presses: 9, flow: flow))
        var r = request(1, at: 3)
        r.finish = fresh
        XCTAssertNil(r.interruption(revision: 2, keys: fresh.keys, flow: flow, pressed: false))
        XCTAssertNotNil(r.interruption(revision: 2, keys: 13, flow: flow, pressed: false))
        XCTAssertNotNil(r.interruption(revision: 3, keys: 12, flow: flow, pressed: false))
        XCTAssertNotNil(r.interruption(revision: 2, keys: 12, flow: flow, pressed: true))
        flow.receive(.typingStarted)
        flow.receive(.typingStopped)
        XCTAssertFalse(fresh.current(now: 3.1, presses: 9, flow: flow))
    }

    // Real release spacing from the two triple-clicks, with synthetic press lengths and AX costs.
    // Count eligible writes at the production admission/cancellation boundary, without touching the desktop. — GPT-6.3 Astra
    func testNeitherInputFocusedOnlyFinalReleaseMayFocusItsPane() throws {
        for pane in ["main", "side"] {
            for releases in [[0.0, 0.166], [0.0, 0.166, 0.309], [0.0, 0.139, 0.386]] {
                for active in [false, true] {
                    var flow = PaneClickFocus.FlowActivity()
                    if active { flow.receive(.typingStarted) }
                    let path = hit(pane)
                    let unfocused = PaneClickFocus.Path(nodes: [.init(role: "AXGroup", isEditable: false, isFocused: true)],
                                                         window: 7, windowFrame: window)
                    var writes: [Int] = []
                    for (i, release) in releases.enumerated() {
                        let click = request(i + 1, at: release - 0.02, pane: pane)
                        let plan = try XCTUnwrap(PaneClickFocus.plan(click: path, focus: unfocused, point: click.point))
                        XCTAssertEqual(plan.pane, pane)
                        let now = release + 0.103
                        let (pending, due) = click.admission(hit: path, now: now, doubleClickInterval: 0.8,
                                                             stop: flow.stopRevision, active: active)
                        let nextPress = i + 1 < releases.count ? releases[i + 1] - 0.02 : .infinity
                        let revision = click.revision + (nextPress <= due ? 1 : 0)
                        guard pending.interruption(revision: revision, keys: 12, flow: flow, pressed: false) == nil else { continue }
                        XCTAssertNotNil(path.conversationIndex(matching: plan, window: 7))
                        XCTAssertEqual(due - now, active ? 1 : 1.5, accuracy: 0.00001)
                        writes.append(i + 1)
                    }
                    XCTAssertEqual(writes, [releases.count], "\(pane) \(releases) active=\(active)")
                }
            }
        }
    }

    func testIdleHighlightCountsFromReleaseAndStillCoversLateDictation() {
        for pane in ["main", "side"] {
            var click = request(2, at: 9.98, pane: pane)
            click.releasedAt = 10
            let plan = click.admission(hit: hit(pane), now: 10.117, doubleClickInterval: 0.8,
                                       stop: 0, active: false)
            XCTAssertEqual(plan.until, 11.5, accuracy: 0.0001)
            XCTAssertGreaterThan(plan.until, 11.25)
            XCTAssertEqual(plan.request.captureDeadline(until: plan.until, active: false, confirmed: true), plan.until)
            XCTAssertEqual(click.admission(hit: hit(pane), now: 10.117, doubleClickInterval: 0.8,
                                           stop: 0, active: false, flowRunning: false).until, 11, accuracy: 0.0001)
            for count in [1, 3] {
                var other = request(count, at: 9.8, pane: pane, drag: count == 1 ? 10 : 0)
                other.releasedAt = 10
                XCTAssertEqual(other.admission(hit: hit(pane), now: 10.12, doubleClickInterval: 0.8,
                                               stop: 0, active: false, flowRunning: false).until, 11)
            }
        }
    }

    func testAskInSideChatGetsOneSecondEvenWithImmediateCapture() {
        for pane in ["main", "side"] {
            for count in [1, 2, 3] {
                var click = request(count, at: 9.8, pane: pane, drag: count == 1 ? 10 : 0)
                click.releasedAt = 10
                let plan = click.admission(hit: hit(pane), now: 10.11, doubleClickInterval: 0.8,
                                           stop: 0, active: true)
                XCTAssertEqual(plan.until, 11)
                for confirmed in [false, true] {
                    XCTAssertEqual(click.captureDeadline(until: plan.until, active: true, confirmed: confirmed), 11)
                }
                XCTAssertNotNil(plan.request.interruption(revision: click.revision + 1, keys: 12, flow: .init(), pressed: false))
                XCTAssertNotNil(plan.request.interruption(revision: click.revision, keys: 13, flow: .init(), pressed: false))
                XCTAssertNotNil(plan.request.interruption(revision: click.revision, keys: 12, flow: .init(), pressed: true))
                XCTAssertEqual(click.admission(hit: hit(pane), now: 12.1, doubleClickInterval: 0.8,
                                               stop: 0, active: true).until, 12.1)
            }
        }
    }

    func testReturnToSplitChatThenSelectSideAndTypeInFlow() throws {
        // The previous chat has detached. The page and then the whole side
        // Conversation have focus, but neither input has it yet. — GPT-6.3 Astra
        var last = "previous-chat", editor: String?
        func outline() -> String? {
            ComposerOutline.pasteTarget(live: ["side", "main"], focused: { $0 == editor },
                remembered: { $0 == last }, primary: { $0 == "main" })?.input
        }
        XCTAssertEqual(outline(), "main")
        var click = request(2, at: 26, pane: "side")
        click.releasedAt = 26
        let path = hit("side")
        let target = try XCTUnwrap(PaneClickFocus.plan(click: path, focus: path, point: click.point, highlight: true))
        let admitted = click.admission(hit: path, now: 26.16, doubleClickInterval: 0.5, stop: 0, active: false)
        XCTAssertEqual(target.pane, "side")
        XCTAssertEqual(outline(), "main", "The native pane border cannot change the expected paste destination")
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.typingStarted)
        let ready = admitted.request.deadlineAfterStart(now: 26.292)
        XCTAssertEqual(ready, 27, accuracy: 0.001)
        XCTAssertNil(admitted.request.interruption(revision: click.revision, keys: 13, flow: flow, pressed: false, flowTyping: true))
        editor = target.pane
        XCTAssertEqual(outline(), "side")
        last = target.pane
        editor = nil
        XCTAssertEqual(outline(), "side")
    }

    func testSideHighlightSurvivesFlowTypingAtTheRecordedCancellationTimesOnly() {
        for elapsed in [0.431, 0.792, 0.434, 1.035] {
            var flow = PaneClickFocus.FlowActivity()
            var drag = request(1, at: 0, pane: "side", drag: 80)
            drag.releasedAt = 0
            let pending = drag.admission(hit: hit("side"), now: 0.16, doubleClickInterval: 0.5, stop: flow.stopRevision, active: false)
            let click = pending.request
            XCTAssertGreaterThan(pending.until, elapsed)
            XCTAssertEqual(click.interruption(revision: 2, keys: 13, flow: flow, pressed: false, flowTyping: true), "newer-key")
            flow.receive(.typingStarted)
            XCTAssertNil(click.interruption(revision: 2, keys: 13, flow: flow, pressed: false, flowTyping: true))
            XCTAssertEqual(click.interruption(revision: 2, keys: 13, flow: flow, pressed: false), "newer-key")
            XCTAssertNotNil(click.interruption(revision: 3, keys: 13, flow: flow, pressed: false, flowTyping: true))
            XCTAssertNotNil(click.interruption(revision: 2, keys: 13, flow: flow, pressed: true, flowTyping: true))
            XCTAssertEqual(request(1, at: 0).interruption(revision: 2, keys: 13, flow: flow, pressed: false, flowTyping: true), "newer-key")
            flow.receive(.typingStopped)
            flow.receive(.typingStarted)
            XCTAssertEqual(click.interruption(revision: 2, keys: 13, flow: flow, pressed: false, flowTyping: true),
                           "flow-state-changed-after-admission")
        }
    }

    func testPartialSideTextHitCanUseMatchingLiveConversationOnly() throws {
        var text = hit("side")
        text.nodes.removeLast()
        var focus = hit("side")
        focus.nodes.removeFirst()
        focus.nodes[0].isFocused = true
        focus.nodes[0].isEditable = false
        let point = request(2, at: 1, pane: "side").point
        XCTAssertEqual(PaneClickFocus.plan(click: text, focus: focus, point: point, highlight: true)?.pane, "side")
        XCTAssertNil(PaneClickFocus.plan(click: text, focus: focus, point: point))
        for role in ["AXLink", "AXButton", "AXTextArea", "AXTextField"] {
            var control = text
            control.nodes.insert(.init(role: role), at: 1)
            XCTAssertNil(PaneClickFocus.plan(click: control, focus: focus, point: point, highlight: true))
        }
        focus.nodes[0].frame = window
        XCTAssertNil(PaneClickFocus.plan(click: text, focus: focus, point: point, highlight: true))
    }

    func testStartingFlowDuringASelectionKeepsActionWindowAndLateCaptureTime() {
        var click = request(2, at: 9.9)
        click.releasedAt = 10
        XCTAssertEqual(click.deadlineAfterStart(now: 10.25), 11)
        XCTAssertEqual(click.deadlineAfterStart(now: 11.4), 11.7, accuracy: 0.001)
    }

    func testKeepSelectedSkipsOnlyHighlightsAndLongerRestoresBothOldWindows() {
        for pane in ["main", "side"] {
            for (count, drag) in [(2, 0.0), (3, 0.0), (1, 20.0)] {
                var click = request(count, at: 9.8, pane: pane, drag: drag)
                click.releasedAt = 10
                click.selection = .keepSelected
                XCTAssertFalse(click.shouldReturnFocus)
                XCTAssertEqual(click.interruption(revision: click.revision, keys: 12, flow: .init(), pressed: false), "keep-selected")
                click.selection = .twoSeconds
                XCTAssertTrue(click.shouldReturnFocus)
                for active in [false, true] {
                    let plan = click.admission(hit: hit(pane), now: 10.1, doubleClickInterval: 0.8, stop: 0, active: active)
                    XCTAssertEqual(plan.until, active ? 12 : 13)
                    XCTAssertEqual(plan.request.captureDeadline(until: plan.until, active: active,
                                                                confirmed: true, running: true), 12)
                    XCTAssertEqual(plan.request.deadlineAfterStart(now: 10.1), 12)
                    XCTAssertEqual(plan.request.deadlineAfterStart(now: 12.6), 12.9, accuracy: 0.001)
                }
            }
            var single = request(1, at: 0, pane: pane)
            single.selection = .keepSelected
            XCTAssertTrue(single.shouldReturnFocus)
            XCTAssertEqual(single.admission(hit: hit(pane), now: 0.1, doubleClickInterval: 0.8, stop: 0, active: true).until, 0.8)
        }
    }

    func testRestartDuringTypingCanAcceptOnlyThatLiveSelectionBeforeFirstBroadcast() {
        typealias Capture = PaneClickFocusController.Capture
        var flow = PaneClickFocus.FlowActivity()
        XCTAssertTrue(Capture.eligible(flow))
        let capture = Capture(pid: 42, selectedAt: 10)
        for pane in ["main", "side"] {
            for count in [2, 3] {
                var click = request(count, at: 9.98, pane: pane)
                click.releasedAt = 10
                let plan = click.admission(hit: hit(pane), now: 10.11, doubleClickInterval: 0.8,
                                           stop: 0, active: flow.isActive)
                XCTAssertEqual(plan.until, 11.5, accuracy: 0.001)
                for time in [10.0, 9.8] {
                    let confirmed = capture.matches(["version": 1, "sourcePID": 42, "selectedAt": time])
                    let due = click.captureDeadline(until: plan.until, active: false, confirmed: confirmed,
                                                    epoch: flow.epoch, running: true)
                    XCTAssertEqual(due, time == 10 ? 11 : 11.5, accuracy: 0.001)
                }
            }
        }
        XCTAssertFalse(flow.isActive)
        flow.receive(.typingStopped)
        XCTAssertFalse(Capture.eligible(flow))
        XCTAssertFalse(Capture.allowsEarlyFocus(active: false, epoch: flow.epoch, confirmed: true, running: true))
        flow.receive(.typingStarted)
        XCTAssertTrue(Capture.eligible(flow))
        flow.reset()
        XCTAssertFalse(Capture.eligible(flow))
    }

    func testOnlyMatchingLiveMouseReceiptCanShortenWait() {
        let capture = PaneClickFocusController.Capture(pid: 42, selectedAt: 123.125)
        func matches(_ pid: Int = 42, _ timestamp: Double = 123.125, version: Int = 1) -> Bool {
            capture.matches(["version": version, "sourcePID": pid, "selectedAt": timestamp])
        }
        XCTAssertTrue(matches())
        XCTAssertTrue(matches(42, 123.1251))
        XCTAssertFalse(matches(43))
        XCTAssertFalse(matches(42, 123.108))
        XCTAssertFalse(matches(42, 123.141))
        XCTAssertFalse(matches(42, .nan))
        XCTAssertFalse(matches(version: 2))
        XCTAssertFalse(capture.matches(nil))
        XCTAssertFalse(capture.matches(["sourcePID": 42, "selectedAt": 123.125]))
    }

    func testHighlightCueStaysInOneBarAndAddsNoControlOrWindow() {
        let bar = BarView(frame: CGRect(x: 0, y: 0, width: 600, height: 30))
        let other = BarView(frame: bar.frame)
        let controls = bar.subviews
        func lines(_ view: BarView) -> Int {
            view.layer?.sublayers?.filter { $0.name == "highlightWait" }.count ?? 0
        }
        for _ in 0..<50 {
            bar.showHighlightWait(until: ProcessInfo.processInfo.systemUptime + 3)
            XCTAssertEqual(lines(bar), 1)
            XCTAssertEqual(lines(other), 0)
        }
        bar.endHighlightWait()
        XCTAssertEqual(lines(bar), 0)
        bar.showHighlightWait(until: 0)
        XCTAssertEqual(lines(bar), 0)
        XCTAssertEqual(bar.subviews, controls)
        XCTAssertNil(bar.window)
    }

    func testOnlyFirstTextPressUsesRemainderOfSystemInterval() {
        let first = request(1, at: 10)
        func due(_ click: Request, _ role: String, now: Double = 10.2, interval: Double = 0.8) -> Double {
            click.admission(hit: hit("main", role: role), now: now, doubleClickInterval: interval,
                            stop: 0, active: true).until
        }
        XCTAssertEqual(due(first, "AXStaticText"), 10.8, accuracy: 0.00001)
        XCTAssertEqual(due(first, "AXStaticText", interval: 0.33), 10.33, accuracy: 0.00001)
        XCTAssertEqual(due(first, "AXStaticText", now: 11), 11)
        XCTAssertEqual(due(first, "AXGroup"), 10.2)
        XCTAssertEqual(due(request(1, at: 10, drag: 5), "AXStaticText"), 11.2, accuracy: 0.00001)
        XCTAssertEqual(due(request(2, at: 10), "AXStaticText"), 11.2, accuracy: 0.00001)
    }

    func testMissingOrFutureEventTimeCannotSkipOrExtendRecognition() {
        XCTAssertEqual(Request.pressTime(timestamp: 9.97, receivedAt: 10), 9.97)
        XCTAssertEqual(Request.pressTime(timestamp: 0, receivedAt: 10), 10)
        XCTAssertEqual(Request.pressTime(timestamp: 24, receivedAt: 10), 10)
    }

    func testHeldSecondPressAndAppReturnNeverUseStaleTarget() {
        let flow = PaneClickFocus.FlowActivity()
        let second = request(2, at: 5, pane: "side").admission(hit: hit("side"), now: 5.11, doubleClickInterval: 0.8,
                                                 stop: 0, active: false).request
        XCTAssertNotNil(second.interruption(revision: 4, keys: 12, flow: flow, pressed: true))
        var returning = request(1, at: 0)
        returning.appReturn = true
        XCTAssertEqual(returning.interruption(revision: 2, keys: 12, flow: flow, pressed: true),
                       "mouse-pressed-during-app-return")
        XCTAssertNil(returning.interruption(revision: 2, keys: 12, flow: flow, pressed: false))
    }

    func testSingleTextClickKeepsExactPaneRenewalButDraftAndManualControlsRemainNative() throws {
        for pane in ["main", "side"] {
            let first = request(1, at: 20, pane: pane)
            let message = hit(pane)
            var editor = message
            editor.nodes[0] = .init(role: "AXTextArea", frame: CGRect(x: first.point.x - 40, y: 730, width: 180, height: 50),
                                    isEditable: true, isFocused: true)
            let plan = try XCTUnwrap(PaneClickFocus.plan(click: message, focus: editor, point: first.point))
            let pending = first.admission(hit: message, now: 20.1, doubleClickInterval: 0.8, stop: 0, active: false)
            XCTAssertEqual(pending.until, 20.8, accuracy: 0.00001)
            XCTAssertNil(pending.request.interruption(revision: 2, keys: 12, flow: .init(), pressed: false))
            XCTAssertEqual(plan.pane, pane)
            XCTAssertNil(message.conversationIndex(matching: plan, window: 8))
            for role in ["AXButton", "AXLink", "AXTextArea", "AXTextField"] {
                var control = message
                control.nodes.insert(.init(role: role), at: 1)
                XCTAssertNil(PaneClickFocus.plan(click: control, focus: editor, point: first.point))
            }
        }
    }

    func testWholeChatClickNeverDefocusesTheInputAndOnlyFollowsItsOwnConversation() {
        typealias Action = PaneClickFocusController.ClickAction
        // The old two-write reset could be interrupted with the entire pane focused.
        XCTAssertEqual(Action.resolve(onInput: true, onConversation: false, unchanged: true, selection: 0), .placeCaret)
        XCTAssertEqual(Action.resolve(onInput: true, onConversation: false, unchanged: false, selection: 0), .placeCaret)
        XCTAssertEqual(Action.resolve(onInput: false, onConversation: true, unchanged: false, selection: 0), .focusInput)
        XCTAssertEqual(Action.resolve(onInput: false, onConversation: false, unchanged: false, selection: 0), .skip)
        XCTAssertEqual(Action.resolve(onInput: false, onConversation: false, unchanged: true, selection: 0), .focusInput)
        for length: Int? in [1, nil] {
            XCTAssertEqual(Action.resolve(onInput: true, onConversation: false, unchanged: true, selection: length), .skip)
            XCTAssertEqual(Action.resolve(onInput: false, onConversation: true, unchanged: false, selection: length), .skip)
        }
    }

    func testFailedClickCanOnlyRecoverInsideTheOriginalVerificationWindow() {
        for remaining in [-0.01, 0, 0.025, 0.1, 0.15, 0.2] {
            for allowed in [true, false] {
                for onPane in [true, false] {
                    let retry = PaneClickFocusController.shouldRecover(allowed: allowed, onConversation: onPane, remaining: remaining)
                    XCTAssertEqual(retry, allowed && onPane && [0.025, 0.1].contains(remaining))
                }
            }
        }
    }

    func testBusySideChatStillRequiresProofWhenItsFirstRereadTakes233Milliseconds() {
        typealias Read = PaneClickFocusController.FocusRead
        // A real side-chat recheck completed 233 ms after the missing read.
        // The former 200 ms write-verification budget discarded even valid evidence here.
        let start = 10.0
        let late = start + 0.233
        XCTAssertEqual(Read.resolve(sameWindow: true, retryDeadline: start + Read.budget, now: late), .proveConversation)
        XCTAssertEqual(Read.resolve(sameWindow: false, retryDeadline: start + Read.budget, now: late), .stop)
    }

    func testMissingFocusReadsShareOneDeadlineAndStopOnWindowChange() {
        typealias Read = PaneClickFocusController.FocusRead
        let deadline = 10.0 + Read.budget
        func decision(_ attempt: Int, _ now: TimeInterval, _ match: Bool? = nil) -> Read {
            Read.resolve(sameWindow: match, retryDeadline: deadline, now: now, missingFocus: true, attempt: attempt)
        }
        XCTAssertEqual(decision(1, 10.233), .retry)
        XCTAssertEqual(decision(2, 10.4), .retry)
        XCTAssertEqual(decision(3, 10.5), .stop)
        XCTAssertEqual(decision(1, 10.233, false), .stop)
        XCTAssertEqual(decision(1, deadline - 0.01), .stop)
        XCTAssertEqual(decision(1, deadline), .stop)
    }

    func testMissingFocusAfterTextClickSpacesReadsAndRequiresFreshConversationProof() {
        typealias Read = PaneClickFocusController.FocusRead
        let now = 10.0
        let deadline = now + Read.budget
        XCTAssertEqual(Read.resolve(sameWindow: true, retryDeadline: nil, now: now), .ready)
        XCTAssertEqual(Read.resolve(sameWindow: false, retryDeadline: nil, now: now), .stop)
        XCTAssertEqual(Read.resolve(sameWindow: nil, retryDeadline: nil, now: now), .retry)
        XCTAssertGreaterThan(Read.delay, 0)
        XCTAssertLessThan(Read.delay, Read.budget)
        XCTAssertLessThanOrEqual(Read.budget, 0.75)
        for match: Bool? in [true, false, nil] {
            let decision = Read.resolve(sameWindow: match, retryDeadline: deadline, now: now + Read.delay)
            XCTAssertEqual(decision, match == false ? .stop : .proveConversation)
            XCTAssertEqual(Read.resolve(sameWindow: match, retryDeadline: deadline, now: deadline), .stop)
        }
    }

    func testRecheckAfterTransientFocusLossRequiresTheActualClickedConversation() throws {
        for pane in ["main", "side"] {
            let click = hit(pane)
            let plan = try XCTUnwrap(PaneClickFocus.plan(click: click, focus: click, point: request(1, at: 1, pane: pane).point))
            var live = click
            live.nodes.removeFirst()
            live.nodes[0].isFocused = true
            live.nodes[0].isEditable = false
            func accepts(_ path: PaneClickFocus.Path, window: UInt = 7) -> Bool {
                PaneClickFocusController.focusedConversation(path, plan: plan, window: window)
            }
            XCTAssertTrue(accepts(live))
            XCTAssertFalse(accepts(live, window: 8))
            for role in ["AXGroup", "AXButton", "AXLink", "AXTextArea", "AXDialog"] {
                var nested = live
                nested.nodes.insert(.init(role: role, isEditable: false, isFocused: true), at: 0)
                XCTAssertFalse(accepts(nested))
            }
            var other = live
            other.nodes[0].frame = plan.frame.offsetBy(dx: 1, dy: 0)
            XCTAssertFalse(accepts(other))
            other = live
            other.nodes[1] = hit(pane == "main" ? "side" : "main").nodes[2]
            XCTAssertFalse(accepts(other))
            for flag: Bool? in [nil, false] {
                other = live
                other.nodes[0].isFocused = flag
                XCTAssertFalse(accepts(other))
            }
            live.isStable = false
            XCTAssertFalse(accepts(live))
        }
    }

    func testDeepComposerRecoveryRequiresTheSameNearestConversation() throws {
        for pane in ["main", "side"] {
            let click = hit(pane)
            let plan = try XCTUnwrap(PaneClickFocus.plan(click: click, focus: click,
                point: request(1, at: 1, pane: pane).point))
            var live = hit(pane, role: "AXTextArea")
            live.nodes.insert(contentsOf: Array(repeating: .init(role: "AXGroup"), count: 12), at: 1)
            func accepts(_ path: PaneClickFocus.Path, window: UInt = 7) -> Bool {
                PaneClickFocusController.confirmedAncestor(in: path, plan: plan, window: window) != nil
            }
            XCTAssertTrue(accepts(live))
            XCTAssertFalse(accepts(live, window: 8))
            XCTAssertFalse(accepts(hit(pane == "main" ? "side" : "main")))
            for role in ["AXWebArea", "AXDialog", "AXSheet", ""] {
                var embedded = live
                embedded.nodes.insert(.init(role: role), at: 1)
                XCTAssertFalse(accepts(embedded))
            }
            var nested = live
            nested.nodes.insert(.init(role: "AXGroup", isConversation: true), at: 1)
            XCTAssertFalse(accepts(nested))
            live.isStable = false
            XCTAssertFalse(accepts(live))
        }
    }

    func testWholePanePressCannotSurviveStopOrNewMouseInput() {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.recordingStarted)
        let plain = request(1, at: 4).admission(hit: hit("main", role: "AXGroup"), now: 4.6,
            doubleClickInterval: 0.5, stop: flow.stopRevision, active: true).request
        XCTAssertFalse(plain.highlight || plain.firstTextClick)
        XCTAssertNil(plain.interruption(revision: 2, keys: 12, flow: flow, pressed: false))
        XCTAssertNotNil(plain.interruption(revision: 2, keys: 12, flow: flow, pressed: true))
        flow.receive(.recordingStopped)
        XCTAssertNotNil(plain.interruption(revision: 2, keys: 12, flow: flow, pressed: false))
    }

    func testNewerInputAndStopRetireFirstTextPressWithoutReplayingKeys() {
        var flow = PaneClickFocus.FlowActivity()
        flow.receive(.recordingStarted)
        let pending = request(1, at: 4).admission(hit: hit("main"), now: 4.2, doubleClickInterval: 0.8,
                                                   stop: flow.stopRevision, active: true).request
        XCTAssertNil(pending.interruption(revision: 2, keys: 12, flow: flow, pressed: false))
        XCTAssertNotNil(pending.interruption(revision: 3, keys: 12, flow: flow, pressed: false))
        XCTAssertNotNil(pending.interruption(revision: 2, keys: 13, flow: flow, pressed: false))
        XCTAssertNotNil(pending.interruption(revision: 2, keys: 12, flow: flow, pressed: true))
        flow.receive(.typingStarted)
        XCTAssertNil(pending.interruption(revision: 2, keys: 12, flow: flow, pressed: false))
        flow.receive(.typingStopped)
        flow.receive(.typingStarted)
        XCTAssertNotNil(pending.interruption(revision: 2, keys: 12, flow: flow, pressed: false))
    }
}
