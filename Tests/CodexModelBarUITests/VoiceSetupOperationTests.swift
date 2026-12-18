import CodexModelBarCore
import XCTest
@testable import CodexModelBar

final class VoiceSetupOperationTests: XCTestCase {
    private final class Fixture {
        var value = VoiceSetupOperation.Reading(model: "gpt-6.1-sol", reasoning: "xhigh", speed: .fast)
        var models = [CodexModel(id: "gpt-6.1-sol", displayName: "GPT-6.1 Sol", supportedEfforts: ["high", "xhigh"], speedTiers: [.fast, .ultrafast]),
                      CodexModel(id: "gpt-6.2-sol", displayName: "GPT-6.2 Sol", supportedEfforts: ["high", "xhigh"], speedTiers: [.fast, .ultrafast])]
        var current = true
        var actions: [String] = []
        var reads = 0
        var modelResult = true
        var speedResult = true
        var modelResetsChoices = false
        var cancelAfterModel = false
        var readFailsAfterModel = false
        var inspectionRefusal: String?

        var controls: VoiceSetupOperation.Controls {
            .init(isCurrent: { self.current }, inspect: {
                self.reads += 1
                if let reason = self.inspectionRefusal { return .refused(reason) }
                if self.readFailsAfterModel && !self.actions.isEmpty { return .refused("native-model-readback-unavailable") }
                return .confirmed(self.value)
            }, selectModel: { model in
                self.actions.append("model:" + model.id)
                self.value = .init(model: model.id,
                                   reasoning: self.modelResetsChoices ? "high" : self.value.reasoning,
                                   speed: self.modelResetsChoices ? .standard : self.value.speed)
                if self.cancelAfterModel { self.current = false }
                return self.modelResult
            }, selectReasoning: { model, effort in
                self.actions.append("reasoning:" + effort)
                self.value = .init(model: model, reasoning: effort, speed: self.value.speed)
                return true
            }, selectSpeed: { speed in
                self.actions.append("speed:" + speed.rawValue)
                self.value = .init(model: self.value.model, reasoning: self.value.reasoning, speed: speed)
                return self.speedResult
            })
        }

        func run(phase: VoiceSetupRequest.Phase = .apply, policy: VoiceSetupRequest.ModelPolicy = .latestSol,
                 speed: VoiceSetupRequest.Speed = .ultrafast,
                 model: String = "gpt-6.1-sol", effort: String = "xhigh", baselineSpeed: String? = "fast", independent: Bool = false, target: String? = nil, effortTarget: String? = nil) -> VoiceSetupReceipt {
            let request = VoiceSetupRequest(requestId: UUID(), callToken: "\(UUID()):\(UUID()):108",
                expiresAtMs: Int64((Date().timeIntervalSince1970 + 20) * 1000), chatTitle: "Exact Voice chat",
                phase: phase, modelPolicy: policy, speed: speed,
                expectedModel: model, expectedReasoning: effort, expectedSpeed: baselineSpeed, targetModel: target, targetReasoning: effortTarget, modelAndReasoningOnly: independent ? true : nil)
            return VoiceSetupOperation.run(request, models: models, controls: controls)
        }
    }

    func testNewVoiceCanConfirmEffortWithoutReadingOrSettingSpeed() {
        let f = Fixture(), model = "gpt-6.3-astra"
        f.models.append(.init(id: model, displayName: "Astra", supportedEfforts: ["medium", "xhigh"], speedTiers: [.fast]))
        f.value = .init(model: model, reasoning: "xhigh", speed: nil)
        func run(_ phase: VoiceSetupRequest.Phase, _ baseline: String) -> VoiceSetupReceipt {
            f.run(phase: phase, policy: .configured, speed: .preserve, model: model, effort: baseline,
                  baselineSpeed: nil, independent: true, target: model, effortTarget: "medium")
        }
        let before = run(.inspect, "xhigh")
        XCTAssertEqual(before.result, .inspected)
        XCTAssertEqual(before.modelAndReasoningOnly, true)
        XCTAssertNil(before.beforeSpeed)
        XCTAssertEqual(run(.apply, "medium").reason, "baseline-changed")
        XCTAssertTrue(f.actions.isEmpty)
        let after = run(.apply, "xhigh")
        XCTAssertEqual(after.result, .applied)
        XCTAssertEqual(after.afterReasoning, "medium")
        XCTAssertNil(after.selectedSpeed)
        XCTAssertFalse(after.nativeSpeedDefaultMayChange)
        XCTAssertEqual(run(.verify, "medium").result, .verified)
        XCTAssertEqual(run(.apply, "medium").result, .alreadySelected)
        XCTAssertEqual(f.actions, ["reasoning:medium"])
        XCTAssertEqual(f.run().result, .refused, "Legacy operations still require a speed")
        f.current = false
        XCTAssertEqual(run(.verify, "medium").result, .refused)
    }

    func testModelAndEffortWithoutTierRespectSelectionAndFailedReadback() {
        let f = Fixture()
        f.value = .init(model: "gpt-6.1-sol", reasoning: "xhigh", speed: nil)
        f.readFailsAfterModel = true
        let result = f.run(policy: .configured, speed: .preserve, baselineSpeed: nil, independent: true,
                           target: "gpt-6.2-sol", effortTarget: "high")
        XCTAssertEqual(result.result, .refused)
        XCTAssertEqual(f.actions, ["model:gpt-6.2-sol"])
        XCTAssertNil(result.afterReasoning)
    }

    func testConfiguredChoiceReportsActualSpeedWithNoSharedTierWrite() {
        let f = Fixture()
        f.models.append(.init(id: "gpt-6.3-astra", displayName: "Astra", supportedEfforts: ["high"], speedTiers: [.fast]))
        f.modelResetsChoices = true
        let receipt = f.run(policy: .configured, speed: .preserve, target: "gpt-6.3-astra", effortTarget: "high")
        XCTAssertEqual(receipt.result, .applied)
        XCTAssertEqual(receipt.afterReasoning, "high")
        XCTAssertEqual(receipt.selectedSpeed, "standard")
        XCTAssertFalse(receipt.nativeSpeedDefaultMayChange)
        XCTAssertEqual(f.actions, ["model:gpt-6.3-astra"])
        let verified = f.run(phase: .verify, policy: .configured, speed: .preserve, model: "gpt-6.3-astra", effort: "high",
                             baselineSpeed: "standard", target: "gpt-6.3-astra", effortTarget: "high")
        XCTAssertEqual(verified.result, .verified)
        XCTAssertEqual(f.actions.count, 1)
    }

    func testConfiguredReasoningAloneAndRefusedTargets() {
        let f = Fixture()
        for pair in [("unknown", "high"), ("gpt-6.1-sol", "absent"), ("", "high")] {
            XCTAssertEqual(f.run(policy: .configured, speed: .preserve, target: pair.0, effortTarget: pair.1).result, .refused)
        }
        XCTAssertEqual(f.run(policy: .configured, speed: .fast, target: "gpt-6.1-sol", effortTarget: "high").result, .refused)
        XCTAssertEqual(f.run(policy: .latestSol, target: "gpt-6.1-sol", effortTarget: "high").result, .refused)
        XCTAssertEqual(f.run(policy: .configured, speed: .preserve, model: "changed", target: "gpt-6.1-sol", effortTarget: "high").reason, "baseline-changed")
        XCTAssertTrue(f.actions.isEmpty)
        XCTAssertEqual(f.run(policy: .configured, speed: .preserve, target: "gpt-6.1-sol", effortTarget: "high").result, .applied)
        XCTAssertEqual(f.actions, ["reasoning:high"])
    }

    func testInspectionResolvesNumericNewestVisibleSolWithoutSelecting() {
        let f = Fixture()
        f.models += [.init(id: "gpt-6.10-sol", displayName: "Sol", supportedEfforts: ["xhigh"]),
                     .init(id: "gpt-7-sol", displayName: "Sol", hidden: true),
                     .init(id: "gpt-9-astra", displayName: "Astra")]
        let receipt = f.run(phase: .inspect)
        XCTAssertEqual(receipt.result, .inspected)
        XCTAssertEqual(receipt.resolvedModel, "gpt-6.10-sol")
        XCTAssertEqual(receipt.beforeModel, "gpt-6.1-sol")
        XCTAssertEqual(receipt.beforeReasoning, "xhigh")
        XCTAssertEqual(receipt.beforeSpeed, "fast")
        XCTAssertEqual(f.actions, [])
    }

    func testNativeInspectionRefusalSurvivesEveryPhaseWithoutClaimingAMissingCallOrSelecting() {
        for phase in [VoiceSetupRequest.Phase.inspect, .apply, .verify] {
            for reason in ["speed-menu-unavailable", "speed-selection-unreadable", "speed-menu-cleanup-unconfirmed",
                           "native-model-unreadable", "native-model-readback-unavailable", "native-model-changed", "native-reasoning-changed"] {
                let f = Fixture()
                f.inspectionRefusal = reason
                let receipt = f.run(phase: phase)
                XCTAssertEqual(receipt.result, .refused)
                XCTAssertEqual(receipt.reason, reason)
                XCTAssertEqual(f.reads, 1)
                XCTAssertEqual(f.actions, [])
                XCTAssertNil(receipt.beforeModel)
                XCTAssertNil(receipt.afterModel)
                XCTAssertNil(receipt.selectedSpeed)
            }
        }
    }

    func testExpiredCurrentCallGuardDoesNotInspectOrSubstituteANativeRefusal() {
        let f = Fixture()
        f.current = false
        f.inspectionRefusal = "speed-menu-cleanup-unconfirmed"
        XCTAssertEqual(f.run(phase: .inspect).reason, "call-or-composer-unavailable")
        XCTAssertEqual(f.reads, 0)
        XCTAssertEqual(f.actions, [])
    }

    func testNativeReadbackRefusalAfterModelChoiceDoesNotReplayOrUseStaleAfterState() {
        let f = Fixture()
        f.readFailsAfterModel = true
        let receipt = f.run()
        XCTAssertEqual(receipt.reason, "native-model-readback-unavailable")
        XCTAssertEqual(f.reads, 2)
        XCTAssertEqual(f.actions, ["model:gpt-6.2-sol"])
        XCTAssertNil(receipt.afterModel)
        XCTAssertNil(receipt.selectedSpeed)
    }

    func testApplyUsesOneModelAndOneSpeedAndVerifyNeverSelects() {
        let f = Fixture()
        let applied = f.run()
        XCTAssertEqual(applied.result, .applied)
        XCTAssertEqual(f.actions, ["model:gpt-6.2-sol", "speed:Ultrafast"])
        XCTAssertEqual(applied.beforeReasoning, applied.afterReasoning)
        XCTAssertEqual(applied.afterModel, "gpt-6.2-sol")
        XCTAssertEqual(applied.selectedSpeed, "ultrafast")
        XCTAssertTrue(applied.nativeSpeedDefaultMayChange)
        XCTAssertEqual(applied.effectiveFirstTurn, "unverified")
        f.actions = []
        let verified = f.run(phase: .verify, model: "gpt-6.2-sol", baselineSpeed: "ultrafast")
        XCTAssertEqual(verified.result, .verified)
        XCTAssertEqual(f.actions, [])
        XCTAssertFalse(verified.nativeSpeedDefaultMayChange)
    }

    func testEveryBaselineFieldMustMatchBeforeAnySelection() {
        for (model, effort, speed) in [("other", "xhigh", "fast"), ("gpt-6.1-sol", "high", "fast"),
                                      ("gpt-6.1-sol", "xhigh", "standard")] {
            let f = Fixture()
            let receipt = f.run(model: model, effort: effort, baselineSpeed: speed)
            XCTAssertEqual(receipt.reason, "baseline-changed")
            XCTAssertEqual(f.actions, [])
        }
    }

    func testUnsupportedReasoningOrTierRefusesBeforeModelChange() {
        for unsupportedEffort in [true, false] {
            let f = Fixture()
            if unsupportedEffort { f.models[1].supportedEfforts = ["high"] }
            else { f.models[1].speedTiers = [.fast] }
            let receipt = f.run()
            XCTAssertEqual(receipt.reason, unsupportedEffort ? "reasoning-unavailable" : "tier-unavailable")
            XCTAssertEqual(f.actions, [])
        }
    }

    func testModelOnlyPreservesInspectedSpeedAndRestoresReasoningIfNativeModelChoiceResetsThem() {
        let f = Fixture()
        f.modelResetsChoices = true
        let receipt = f.run(speed: .preserve)
        XCTAssertEqual(receipt.result, .applied)
        XCTAssertEqual(f.actions, ["model:gpt-6.2-sol", "reasoning:xhigh", "speed:Fast"])
        XCTAssertEqual(receipt.beforeReasoning, receipt.afterReasoning)
        XCTAssertEqual(receipt.selectedSpeed, "fast")
    }

    func testExplicitSpeedPreservesExistingModel() {
        let f = Fixture()
        let receipt = f.run(policy: .preserve, speed: .standard)
        XCTAssertEqual(receipt.result, .applied)
        XCTAssertEqual(f.actions, ["speed:Standard"])
        XCTAssertEqual(receipt.beforeModel, receipt.afterModel)
    }

    func testAlreadySelectedDoesNotWrite() {
        let f = Fixture()
        let receipt = f.run(policy: .preserve, speed: .preserve)
        XCTAssertEqual(receipt.result, .alreadySelected)
        XCTAssertEqual(f.actions, [])
        XCTAssertFalse(receipt.nativeSpeedDefaultMayChange)
    }

    func testVerifyWrongSpeedRefusesWithoutRepairingIt() {
        let f = Fixture()
        let receipt = f.run(phase: .verify, policy: .preserve)
        XCTAssertEqual(receipt.reason, "selection-unconfirmed")
        XCTAssertEqual(f.actions, [])
    }

    func testUncertainModelActionIsNotReplayedOrReportedAsOldAfterState() {
        let f = Fixture()
        f.modelResult = false
        let receipt = f.run()
        XCTAssertEqual(receipt.result, .refused)
        XCTAssertEqual(f.actions, ["model:gpt-6.2-sol"])
        XCTAssertNil(receipt.afterModel)
        XCTAssertNil(receipt.afterReasoning)
        XCTAssertNil(receipt.selectedSpeed)
    }

    func testUncertainSpeedActionHasNoFalseAfterReadbackOrReplay() {
        let f = Fixture()
        f.speedResult = false
        let receipt = f.run(policy: .preserve)
        XCTAssertEqual(f.actions, ["speed:Ultrafast"])
        XCTAssertEqual(receipt.reason, "speed-selection-unconfirmed")
        XCTAssertNil(receipt.selectedSpeed)
        XCTAssertTrue(receipt.nativeSpeedDefaultMayChange)
    }

    func testLostCallOrUnavailableReadbackAfterModelStopsDependentActions() {
        for lostCall in [true, false] {
            let f = Fixture()
            f.cancelAfterModel = lostCall
            f.readFailsAfterModel = !lostCall
            let receipt = f.run()
            XCTAssertEqual(receipt.result, .refused)
            XCTAssertEqual(f.actions, ["model:gpt-6.2-sol"])
            XCTAssertNil(receipt.afterModel)
        }
    }
}
