import Foundation

/// One read-only Agent Flow status request per Codex highlight. An explicit Pause is
/// different from typing with the microphone off, even when both return the keyboard.
/// No text, app targets or recording commands cross this boundary. — GPT-6.3 Astra
struct FlowSelectionCheck {
    static let requestName = "com.ethansk.AgentFlow.newChatRecording.v1"
    static let resultName = "com.ethansk.AgentFlow.newChatRecording.result.v1"
    static let pausedName = "com.ethansk.agentflow.recordingPaused.v1"

    let pid: pid_t
    let id = UUID()
    private(set) var state: State = .waiting
    private(set) var recording = false
    enum State: String {
        case waiting, available, legacy, paused, stopping
        var permitsFocus: Bool { self == .available || self == .legacy }
    }

    /// Main may keep waiting for a matching reply. Only an active, verified Flow
    /// process can own intervening keys at the AX write boundary. — GPT-6.3 Astra
    func allowsTyping(owner: pid_t?, scheduling: Bool, stableRead: Bool) -> Bool {
        if scheduling { return state == .waiting || state == .available }
        return state == .available && stableRead && pid > 0 && owner == pid
    }

    func request(at date: Date) -> Notification {
        Notification(name: Notification.Name(Self.requestName), object: id.uuidString,
                     userInfo: ["version": 1, "action": "recordingStatus", "sentAt": date.timeIntervalSince1970])
    }

    /// A Pause during the wait vetoes even an earlier “not paused” reply.
    /// Resuming is never permission to reuse the old selection. — GPT-6.3 Astra
    mutating func receive(_ note: Notification) {
        guard let info = note.userInfo, info["version"] as? Int == 1, info["providerPid"] as? Int == Int(pid) else { return }
        if note.name.rawValue == Self.pausedName {
            state = .paused
            return
        }
        guard state == .waiting, note.name.rawValue == Self.resultName,
              let token = note.object as? String, UUID(uuidString: token) == id,
              info["action"] as? String == "recordingStatus", info["phase"] as? String == "ready",
              info["reason"] as? String == "none", let stopping = Self.flag(info["stopping"]) else { return }
        recording = Self.flag(info["recording"]) == true && !stopping
        if stopping { state = .stopping }
        else if let paused = Self.flag(info["paused"]) { state = paused ? .paused : .available }
        else if info["paused"] == nil { state = .legacy } // Older Flow versions reply without a Pause field.
    }

    private static func flag(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }
}
