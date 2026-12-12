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
                        XCTAssertEqual(due - now, active ? 0.3 : 3, accuracy: 0.00001)
                        writes.append(i + 1)
                    }
                    XCTAssertEqual(writes, [releases.count], "\(pane) \(releases) active=\(active)")
                }
            }
        }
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
        XCTAssertEqual(due(request(1, at: 10, drag: 5), "AXStaticText"), 10.5, accuracy: 0.00001)
        XCTAssertEqual(due(request(2, at: 10), "AXStaticText"), 10.5, accuracy: 0.00001)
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
