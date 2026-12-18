// Sequences existing native owners; injected controls let tests prove refusal/read-only/once-only behaviour without touching Codex. — GPT-6.1 Sol
import CodexModelBarCore
import Foundation

enum VoiceSetupOperation {
    struct Reading: Equatable {
        let model: String
        let reasoning: String
        let speed: ResponseSpeed?
    }
    enum Inspection {
        case confirmed(Reading)
        case refused(String)
    }
    struct Controls {
        let isCurrent: () -> Bool
        let inspect: () -> Inspection
        let selectModel: (CodexModel) -> Bool
        let selectReasoning: (String, String) -> Bool
        let selectSpeed: (ResponseSpeed) -> Bool
    }

    /// No retry or rollback replays a possibly completed native choice. — GPT-6.1 Sol
    static func run(_ request: VoiceSetupRequest, models: [CodexModel], controls: Controls) -> VoiceSetupReceipt {
        var receipt = VoiceSetupReceipt(request)
        var inspectionRefusal: String?
        func current() -> Bool { request.isCurrent && controls.isCurrent() }
        func inspect() -> Reading? {
            switch controls.inspect() {
            case .confirmed(let reading):
                guard request.independent == (reading.speed == nil) else {
                    inspectionRefusal = "speed-contract-mismatch"
                    return nil
                }
                return reading
            case .refused(let reason): inspectionRefusal = reason; return nil
            }
        }
        func observe(_ reading: Reading) {
            receipt.afterModel = reading.model; receipt.afterReasoning = reading.reasoning
            receipt.selectedSpeed = reading.speed?.rawValue.lowercased()
        }
        func clearAfter() {
            receipt.afterModel = nil; receipt.afterReasoning = nil; receipt.selectedSpeed = nil
        }
        // Native read failures previously looked like a missing call/composer. Keep their actual refusal without retrying. Found and fixed by GPT-6.1 Sol.
        func refuse(_ reason: String) -> VoiceSetupReceipt { receipt.reason = inspectionRefusal ?? reason; return receipt }
        guard current(), let before = inspect(), current() else { return refuse("call-or-composer-unavailable") }
        receipt.beforeModel = before.model; receipt.beforeReasoning = before.reasoning
        receipt.beforeSpeed = before.speed?.rawValue.lowercased(); observe(before)
        let target: CodexModel?
        switch request.modelPolicy {
        case .preserve: target = models.first { $0.id == before.model }
        case .configured:
            let matches = models.filter { !$0.hidden && $0.id == request.targetModel }
            target = matches.count == 1 ? matches[0] : nil
        case .latestSol:
            target = models.filter { !$0.hidden && $0.id.range(of: #"^gpt-\d+(?:\.\d+)*-sol$"#, options: .regularExpression) != nil }
                .max { $0.id.compare($1.id, options: .numeric) == .orderedAscending }
        }
        guard let target else { return refuse("model-unavailable") }
        receipt.resolvedModel = target.id
        if request.phase == .inspect { receipt.result = .inspected; return receipt }
        guard before.model == request.expectedModel, before.reasoning == request.expectedReasoning,
              before.speed?.rawValue.lowercased() == request.expectedSpeed else { return refuse("baseline-changed") }
        let speed = request.speed.tier ?? before.speed
        if request.modelPolicy != .configured {
            guard let speed, speed == .standard || target.speedTiers.contains(speed) else { return refuse("tier-unavailable") }
        }
        let reasoning = request.targetReasoning ?? before.reasoning
        guard target.supportedEfforts.contains(reasoning) else { return refuse("reasoning-unavailable") }
        if request.phase == .verify {
            guard before.model == target.id, before.reasoning == reasoning, before.speed == speed else { return refuse("selection-unconfirmed") }
            receipt.result = .verified; return receipt
        }
        var changed = false
        if before.model != target.id {
            clearAfter()
            guard current(), controls.selectModel(target) else { return refuse("model-selection-unconfirmed") }
            changed = true
        }
        guard current(), var after = inspect(), current() else { return refuse("model-readback-unavailable") }
        observe(after)
        guard after.model == target.id else { return refuse("model-selection-unconfirmed") }
        // If we did not select a model there is no reason the effort should
        // have changed between baseline and apply. Respect any intervening edit.
        if !changed && before.reasoning != after.reasoning { return refuse("baseline-changed") }
        if after.reasoning != reasoning {
            clearAfter()
            guard current(), controls.selectReasoning(target.id, reasoning) else { return refuse("reasoning-selection-unconfirmed") }
            changed = true
            guard current(), let confirmed = inspect(), current() else { return refuse("reasoning-readback-unavailable") }
            after = confirmed; observe(after)
            guard after.model == target.id, after.reasoning == reasoning else { return refuse("reasoning-selection-unconfirmed") }
        }
        // The native menu can remember a tier for other chats. For configured startup
        // report the actual speed after the model change. The scoped thread setter
        // can fill the speed gap without writing a shared default.
        let finalSpeed = request.modelPolicy == .configured ? after.speed : speed
        if after.speed != finalSpeed {
            // This is Codex's ordinary native side effect, accepted by the user; there is no temporary-default transaction. — GPT-6.1 Sol
            guard let speed, current() else { return refuse("speed-selection-unconfirmed") }
            clearAfter()
            receipt.nativeSpeedDefaultMayChange = true
            guard controls.selectSpeed(speed) else { return refuse("speed-selection-unconfirmed") }
            changed = true
        }
        clearAfter()
        guard current(), let confirmed = inspect(), current() else { return refuse("final-readback-unavailable") }
        observe(confirmed)
        guard confirmed.model == target.id, confirmed.reasoning == reasoning, confirmed.speed == finalSpeed else { return refuse("selection-unconfirmed") }
        receipt.result = changed ? .applied : .alreadySelected
        return receipt
    }
}
