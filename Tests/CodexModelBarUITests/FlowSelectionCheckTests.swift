import XCTest
@testable import CodexModelBar

final class FlowSelectionCheckTests: XCTestCase {
    private func result(_ check: FlowSelectionCheck, paused: Any? = false, stopping: Bool = false,
                        provider: Int = 55, action: String = "recordingStatus") -> Notification {
        var info: [String: Any] = ["version": 1, "providerPid": provider, "action": action, "phase": "ready",
                                   "reason": "none", "stopping": stopping, "recording": false, "starting": false]
        info["paused"] = paused
        return Notification(name: .init(FlowSelectionCheck.resultName), object: check.id.uuidString, userInfo: info)
    }

    func testOnlyReadOnlyStatusIsRequested() {
        let check = FlowSelectionCheck(pid: 55)
        let note = check.request(at: Date(timeIntervalSince1970: 123))
        XCTAssertEqual(note.name.rawValue, "com.ethansk.AgentFlow.newChatRecording.v1")
        XCTAssertEqual(note.object as? String, check.id.uuidString)
        XCTAssertEqual(note.userInfo as? [String: AnyHashable], ["version": 1, "action": "recordingStatus", "sentAt": 123.0])
    }

    func testOnlyThisAvailableFlowCanOwnTheInterveningTyping() {
        var check = FlowSelectionCheck(pid: 55)
        XCTAssertTrue(check.allowsTyping(owner: nil, scheduling: true, stableRead: false))
        XCTAssertFalse(check.allowsTyping(owner: 55, scheduling: false, stableRead: true))
        check.receive(result(check))
        XCTAssertTrue(check.allowsTyping(owner: 55, scheduling: false, stableRead: true))
        XCTAssertFalse(check.allowsTyping(owner: 55, scheduling: false, stableRead: false))
        XCTAssertFalse(check.allowsTyping(owner: 56, scheduling: false, stableRead: true))
        XCTAssertFalse(check.allowsTyping(owner: nil, scheduling: false, stableRead: true))
        for pause in [true, nil, false] as [Bool?] {
            var blocked = FlowSelectionCheck(pid: 55)
            blocked.receive(result(blocked, paused: pause, stopping: pause == false))
            XCTAssertFalse(blocked.allowsTyping(owner: 55, scheduling: false, stableRead: true))
            XCTAssertFalse(blocked.allowsTyping(owner: 55, scheduling: true, stableRead: true))
        }
    }

    func testPausedIsDistinctFromTypingAndNoPriorSnapshotIsNeeded() {
        var check = FlowSelectionCheck(pid: 55)
        check.receive(result(check, paused: true))
        XCTAssertFalse(check.state.permitsFocus)
        check.receive(result(check))
        XCTAssertEqual(check.state, .paused)
        var typing = FlowSelectionCheck(pid: 55)
        typing.receive(result(typing))
        XCTAssertEqual(typing.state, .available)
        XCTAssertTrue(typing.state.permitsFocus)
    }

    func testPauseCancelsAlreadyApprovedGestureAndCannotBeUndoneByStaleStatus() {
        for earlierReply in [true, false] {
            var check = FlowSelectionCheck(pid: 55)
            if earlierReply { check.receive(result(check)) }
            check.receive(Notification(name: .init(FlowSelectionCheck.pausedName), userInfo: ["version": 1, "providerPid": 55]))
            check.receive(result(check))
            XCTAssertEqual(check.state, .paused)
            XCTAssertFalse(check.state.permitsFocus)
        }
    }

    func testUnrelatedLateAndMalformedRepliesDoNotAuthoriseFocus() {
        var check = FlowSelectionCheck(pid: 55)
        check.receive(result(FlowSelectionCheck(pid: 55)))
        check.receive(result(check, provider: 33))
        check.receive(result(check, action: "start"))
        check.receive(result(check, paused: "false"))
        check.receive(result(check, paused: 0))
        check.receive(Notification(name: .init(FlowSelectionCheck.pausedName), userInfo: ["version": 1, "providerPid": 99]))
        XCTAssertEqual(check.state, .waiting)
        XCTAssertFalse(check.state.permitsFocus)
        check.receive(result(check, stopping: true))
        XCTAssertEqual(check.state, .stopping)
        XCTAssertFalse(check.state.permitsFocus)
    }

    func testStatusIdentifiesRecordingEvenIfTheBarMissedStart() {
        var check = FlowSelectionCheck(pid: 55)
        var reply = result(check)
        reply.userInfo?["recording"] = true
        check.receive(reply)
        XCTAssertTrue(check.recording)
        XCTAssertTrue(check.state.permitsFocus)
    }

    func testOldStatusReplyWithoutPausePreservesNormalFocus() {
        var check = FlowSelectionCheck(pid: 55)
        check.receive(result(check, paused: nil))
        XCTAssertEqual(check.state, .legacy)
        XCTAssertTrue(check.state.permitsFocus)
    }
}
