import XCTest
@testable import CodexModelBar

final class VoiceSetupCommandTests: XCTestCase {
    private func bytes(phase: String = "inspect", extras: [String: Any] = [:]) throws -> Data {
        var object: [String: Any] = ["requestId": UUID().uuidString, "callToken": "\(UUID()):\(UUID()):108",
            "expiresAtMs": Int64((Date().timeIntervalSince1970 + 20) * 1000), "chatTitle": "Exact Voice chat",
            "phase": phase, "modelPolicy": "latest-supported-sol", "speed": "preserve"]
        object.merge(extras) { _, new in new }
        return try JSONSerialization.data(withJSONObject: object)
    }

    func testApplyAndVerifyRequireAllCanonicalBaselineFields() throws {
        for phase in ["apply", "verify"] {
            let baseline: [String: Any] = ["expectedModel": "gpt-6.2-sol", "expectedReasoning": "xhigh", "expectedSpeed": "fast"]
            XCTAssertTrue(try JSONDecoder().decode(VoiceSetupRequest.self, from: bytes(phase: phase, extras: baseline)).isCurrent)
            for key in baseline.keys {
                var incomplete = baseline; incomplete.removeValue(forKey: key)
                XCTAssertFalse(try JSONDecoder().decode(VoiceSetupRequest.self, from: bytes(phase: phase, extras: incomplete)).isCurrent)
            }
            var noncanonical = baseline; noncanonical["expectedSpeed"] = "Fast"
            XCTAssertFalse(try JSONDecoder().decode(VoiceSetupRequest.self, from: bytes(phase: phase, extras: noncanonical)).isCurrent)
        }
    }

    func testExplicitIndependentEffortRequiresTheConfiguredTargetAndBaseline() throws {
        let baseline: [String: Any] = ["expectedModel": "gpt-6.3-astra", "expectedReasoning": "xhigh",
            "modelPolicy": "configured", "targetModel": "gpt-6.3-astra", "targetReasoning": "medium",
            "modelAndReasoningOnly": true]
        func valid(_ fields: [String: Any]) throws -> Bool {
            try JSONDecoder().decode(VoiceSetupRequest.self, from: bytes(phase: "apply", extras: fields)).isCurrent
        }
        XCTAssertTrue(try valid(baseline))
        for key in baseline.keys {
            var invalid = baseline
            invalid.removeValue(forKey: key)
            XCTAssertFalse(try valid(invalid), key)
        }
        XCTAssertFalse(try valid(baseline.merging(["expectedSpeed":"standard"]) { _, value in value }))
        XCTAssertFalse(try valid(baseline.merging(["speed":"fast"]) { _, value in value }))
    }

    func testUnknownIntentCannotDecodeAndDeadlineIsBounded() throws {
        for extra in [["phase": "execute"], ["speed": "turbo"], ["modelPolicy": "arbitrary-model"]] {
            XCTAssertThrowsError(try JSONDecoder().decode(VoiceSetupRequest.self, from: bytes(extras: extra)))
        }
        for deadline in [Int64(0), Int64((Date().timeIntervalSince1970 + 60) * 1000)] {
            XCTAssertFalse(try JSONDecoder().decode(VoiceSetupRequest.self, from: bytes(extras: ["expiresAtMs": deadline])).isCurrent)
        }
    }

    func testLocalRelayEchoesPhasesRejectsReplayAndNeverDispatchesInvalidBaseline() async throws {
        let name = "voice-setup-test.\(UUID())"
        let command = VoiceSetupCommand(name: name) { request, reply in
            XCTAssertEqual(request.phase, .inspect)
            var receipt = VoiceSetupReceipt(request)
            receipt.result = .inspected
            receipt.beforeModel = "gpt-6.1-sol"; receipt.beforeReasoning = "xhigh"; receipt.beforeSpeed = "fast"
            reply(receipt)
        }
        command.start()
        let request = try bytes()
        let invalid = try bytes(phase: "apply")
        let replies = await Task.detached {
            [request, request, invalid].map { VoiceSpeedCommand.forward($0, remaining: 3, name: name) }
        }.value
        withExtendedLifetime(command) {}
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        let objects = try replies.map { try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap($0)) as? [String: Any]) }
        XCTAssertEqual(objects[0]["requestId"] as? String, sent["requestId"] as? String)
        XCTAssertEqual(objects[0]["callToken"] as? String, sent["callToken"] as? String)
        XCTAssertEqual(objects[0]["expiresAtMs"] as? Int64, sent["expiresAtMs"] as? Int64)
        XCTAssertEqual(objects[0]["phase"] as? String, "inspect")
        XCTAssertEqual(objects[0]["result"] as? String, "inspected")
        XCTAssertEqual(objects[0]["beforeReasoning"] as? String, "xhigh")
        XCTAssertEqual(objects[0]["effectiveFirstTurn"] as? String, "unverified")
        XCTAssertEqual(objects[1]["reason"] as? String, "duplicate-or-busy")
        XCTAssertEqual(objects[2]["reason"] as? String, "invalid-or-expired")
    }
}
