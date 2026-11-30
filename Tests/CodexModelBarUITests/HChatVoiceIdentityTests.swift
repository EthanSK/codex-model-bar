// Offline public-receipt fixtures; no H Chat process or native control is used. — GPT-6.1 Sol
import Foundation
import XCTest
@testable import CodexModelBar

final class HChatVoiceIdentityTests: XCTestCase {
    private let id = UUID()
    private let thread = UUID(), call = UUID()
    private var token: String { "\(thread):\(call):760" }

    private func classify(state: String = "confirmed", status: String = "active", token: String? = nil,
                          replyID: UUID? = nil, version: Int = 1) throws -> HChatVoiceIdentity.Observation {
        let result: [String: Any] = ["status": status, "call": token.map { $0 as Any } ?? NSNull()]
        let bytes = try JSONSerialization.data(withJSONObject: ["version": version, "id": (replyID ?? id).uuidString,
                                                               "state": state, "result": result])
        return HChatVoiceIdentity.classify(bytes, id: id, expected: try XCTUnwrap(VoiceSpeedRequest.Call(self.token)))
    }

    func testOnlyConfirmedExactActiveIdentityMatches() throws {
        XCTAssertEqual(try classify(token: token.lowercased()), .matching)
        XCTAssertNil(try classify(token: token).refusalReason)
        for changed in ["\(UUID()):\(call):760", "\(thread):\(UUID()):760", "\(thread):\(call):761"] {
            XCTAssertEqual(try classify(token: changed), .differentCall)
            XCTAssertEqual(try classify(token: changed).refusalReason, "call-changed")
        }
    }

    func testActualUnknownEnvelopeNeverProvesReplacementOrAllowsSelection() throws {
        // Same public shape observed during the Dinner readiness check; no live call is queried. — GPT-6.1 Sol
        XCTAssertEqual(try classify(state: "unknown", status: "unknown"), .unknown)
        XCTAssertEqual(try classify(state: "unknown", status: "unknown").refusalReason, "call-identity-unknown")
        XCTAssertEqual(try classify(status: "unknown"), .unknown)
        XCTAssertEqual(try classify(state: "unknown", token: token), .unknown)
        XCTAssertEqual(try classify(state: "unknown", token: "\(UUID()):\(UUID()):761"), .unknown)
        XCTAssertEqual(try classify(state: "pending", token: token), .unavailable)
    }

    func testInactiveAndUnavailableRemainDistinctAndStrict() throws {
        XCTAssertEqual(try classify(status: "inactive"), .inactive)
        XCTAssertEqual(try classify(status: "inactive").refusalReason, "call-inactive")
        XCTAssertEqual(try classify(status: "inactive", token: token), .unavailable)
        XCTAssertEqual(try classify(token: token, replyID: UUID()), .unavailable)
        XCTAssertEqual(try classify(token: token, version: 2), .unavailable)
        for invalid in [nil, "bad-token", "\(thread):\(call):0", "\(thread):\(call):-1"] {
            XCTAssertEqual(try classify(token: invalid), .unavailable)
        }
        XCTAssertEqual(try classify(status: "future-status", token: token), .unavailable)
        let expected = try XCTUnwrap(VoiceSpeedRequest.Call(token))
        for bytes in [Data(), Data("{}".utf8), Data(repeating: 32, count: 4097)] {
            XCTAssertEqual(HChatVoiceIdentity.classify(bytes, id: id, expected: expected), .unavailable)
        }
        XCTAssertEqual(HChatVoiceIdentity.Observation.unavailable.refusalReason, "call-identity-unavailable")
    }
}
