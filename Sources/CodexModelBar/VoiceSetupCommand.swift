// H Chat's bounded, exact-call inspect/apply/verify protocol; the speed-only v1 endpoint stays independent. — GPT-6.1 Sol
import AppKit
import CoreFoundation
import CodexModelBarCore
import os

/// New Voice setup carries intent and a canonical baseline, never arbitrary keys or model strings. — GPT-6.1 Sol
struct VoiceSetupRequest: Codable {
    enum Phase: String, Codable { case inspect, apply, verify }
    enum ModelPolicy: String, Codable { case preserve, configured, latestSol = "latest-supported-sol" }
    enum Speed: String, Codable {
        case preserve, standard, fast, ultrafast
        var tier: ResponseSpeed? { ResponseSpeed.allCases.first { $0.rawValue.lowercased() == rawValue } }
    }
    let requestId: UUID
    let callToken: String
    let expiresAtMs: Int64
    let chatTitle: String
    let phase: Phase
    let modelPolicy: ModelPolicy
    let speed: Speed
    let expectedModel: String?
    let expectedReasoning: String?
    let expectedSpeed: String?

    // H Chat resolves the two independent choices from the supported catalogue.
    // Older receivers refuse this new policy instead of silently ignoring its targets.
    var targetModel: String? = nil
    var targetReasoning: String? = nil
    // Negotiated by H Chat only for newly created Voice chats. Never infer a
    // model-only request from a missing or unreadable tier in the older protocol.
    var modelAndReasoningOnly: Bool? = nil
    var independent: Bool { modelAndReasoningOnly == true }
    var validTargets: Bool {
        if modelPolicy != .configured { return !independent && targetModel == nil && targetReasoning == nil }
        if independent && expectedSpeed != nil { return false }
        return (1...256).contains(targetModel?.utf8.count ?? 0)
            && (1...32).contains(targetReasoning?.utf8.count ?? 0) && speed == .preserve
    }

    var identityRequest: VoiceSpeedRequest {
        VoiceSpeedRequest(requestId: requestId, callToken: callToken, expiresAtMs: expiresAtMs,
                          speed: "standard", chatTitle: chatTitle, verifyOnly: true)
    }
    var remaining: TimeInterval { identityRequest.remaining }
    var isCurrent: Bool {
        validTargets && identityRequest.isCurrent && (phase == .inspect ||
            (expectedModel?.isEmpty == false && expectedReasoning?.isEmpty == false
                && (independent || ResponseSpeed.allCases.contains(where: { $0.rawValue.lowercased() == expectedSpeed }))
                && (expectedModel?.utf8.count ?? 0) <= 256 && (expectedReasoning?.utf8.count ?? 0) <= 32))
    }
}

/// Observations remain available on a partial refusal; selected settings never claim the opening turn used them. — GPT-6.1 Sol
struct VoiceSetupReceipt: Encodable {
    enum Result: String, Codable { case inspected, applied, alreadySelected = "already-selected", verified, refused }
    let requestId: UUID
    let callToken: String
    let expiresAtMs: Int64
    let phase: VoiceSetupRequest.Phase
    var modelAndReasoningOnly: Bool?
    var result: Result = .refused
    var beforeModel: String?
    var beforeReasoning: String?
    var beforeSpeed: String?
    var afterModel: String?
    var afterReasoning: String?
    var selectedSpeed: String?
    var displaySpeed: String?
    var resolvedModel: String?
    var reason: String?
    let effectiveFirstTurn = "unverified"
    var nativeSpeedDefaultMayChange = false

    init(_ request: VoiceSetupRequest, reason: String? = nil) {
        requestId = request.requestId; callToken = request.callToken; expiresAtMs = request.expiresAtMs
        phase = request.phase; self.reason = reason
        modelAndReasoningOnly = request.modelAndReasoningOnly
        // An expired relay response cannot establish whether the single apply reached Codex. — GPT-6.1 Sol
        nativeSpeedDefaultMayChange = request.phase == .apply &&
            ["bar-or-completion-unavailable", "completion-unconfirmed"].contains(reason ?? "")
    }
}

/// Reuses the existing CFMessagePort client transport, with a separate typed server and command name. — GPT-6.1 Sol
final class VoiceSetupCommand {
    typealias Handler = (VoiceSetupRequest, @escaping (VoiceSetupReceipt) -> Void) -> Void
    static let argument = "--voice-setup-v1"
    private static let portName = "com.ethansk.codex-model-bar.voice-setup-v1.\(getuid())"
    private let name: String
    private let handler: Handler
    private var port: CFMessagePort?
    private var accepted: [UUID: Int64] = [:]

    init(name: String? = nil, handler: @escaping Handler) { self.name = name ?? Self.portName; self.handler = handler }

    func start() {
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        port = CFMessagePortCreateLocal(nil, name as CFString, { _, _, bytes, info in
            guard let info, let bytes, let result = Unmanaged<VoiceSetupCommand>.fromOpaque(info).takeUnretainedValue().receive(bytes as Data) else { return nil }
            return Unmanaged.passRetained(result as CFData)
        }, &context, nil)
        if let port { CFMessagePortSetDispatchQueue(port, DispatchQueue(label: name)) }
        else { Log.info("voice-setup relay unavailable") }
    }
    deinit { if let port { CFMessagePortInvalidate(port) } }

    static func runClient() -> Int32 {
        var bytes = Data()
        while bytes.count <= 4096 {
            let part = FileHandle.standardInput.readData(ofLength: 4097 - bytes.count)
            if part.isEmpty { break }
            bytes.append(part)
        }
        guard let request = decode(bytes) else { return 2 }
        let reply: Data
        if !request.isCurrent {
            guard let refused = try? JSONEncoder().encode(VoiceSetupReceipt(request, reason: "invalid-or-expired")) else { return 2 }
            reply = refused
        } else if let forwarded = VoiceSpeedCommand.forward(bytes, remaining: request.remaining, name: portName) {
            reply = forwarded
        } else {
            guard let refused = try? JSONEncoder().encode(VoiceSetupReceipt(request, reason: "bar-or-completion-unavailable")) else { return 2 }
            reply = refused
        }
        FileHandle.standardOutput.write(reply + Data([10]))
        return 0
    }

    private static func decode(_ bytes: Data) -> VoiceSetupRequest? {
        guard bytes.count <= 4096 else { return nil }
        return try? JSONDecoder().decode(VoiceSetupRequest.self, from: bytes)
    }

    private func receive(_ bytes: Data) -> Data? {
        guard let request = Self.decode(bytes) else { return nil }
        let encoder = JSONEncoder()
        guard request.isCurrent else { return try? encoder.encode(VoiceSetupReceipt(request, reason: "invalid-or-expired")) }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        accepted = accepted.filter { $0.value > now }
        guard accepted[request.requestId] == nil, accepted.count < 32 else {
            return try? encoder.encode(VoiceSetupReceipt(request, reason: "duplicate-or-busy"))
        }
        accepted[request.requestId] = request.expiresAtMs
        let completion = DispatchSemaphore(value: 0)
        let receipt = OSAllocatedUnfairLock<VoiceSetupReceipt?>(initialState: nil)
        DispatchQueue.main.async { [handler] in
            handler(request) { result in receipt.withLock { $0 = result }; completion.signal() }
        }
        _ = completion.wait(timeout: .now() + max(0, request.remaining))
        let result = receipt.withLock { $0 } ?? VoiceSetupReceipt(request, reason: "completion-unconfirmed")
        Log.info("voice-setup request=\(request.requestId) phase=\(request.phase.rawValue) result=\(result.result.rawValue) reason=\(result.reason ?? "none")")
        return try? encoder.encode(result)
    }
}
