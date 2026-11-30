// Adapts exact-call setup to ModelSwitcher, native reasoning commands and CodexSpeedMenu; never creates a draft or window. — GPT-6.1 Sol
import AppKit
import ApplicationServices
import CodexModelBarCore
import CodexNativeControls

final class VoiceSetupNative {
    let bounds: CGRect
    private(set) var composer: AXUIElement
    private var button: AXUIElement
    private var buttonTitle: String
    private let window: AXUIElement
    private let pane: AXUIElement
    private let app: AXUIElement
    private let request: VoiceSetupRequest
    private let models: [CodexModel]
    private let codex: NSRunningApplication
    private let started: TimeInterval
    private let draft: String
    private var baseline: VoiceSetupOperation.Reading?
    private(set) var selection: CurrentSelection?

    init?(request: VoiceSetupRequest, models: [CodexModel], codex: NSRunningApplication, started: TimeInterval) {
        let app = AXUIElementCreateApplication(codex.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.4)
        guard request.isCurrent, HChatVoiceIdentity.matches(request.identityRequest),
              let call = VoiceSpeedRequest.Call(request.callToken), call.pid == codex.processIdentifier,
              codex.isActive, !Keyboard.userInteracted(since: started),
              let window: AXUIElement = AX.attribute(app, kAXFocusedWindowAttribute), AX.title(window) == request.chatTitle,
              let windows: [AXUIElement] = AX.attribute(app, kAXWindowsAttribute), windows.filter({ AX.title($0) == request.chatTitle }).count == 1,
              let bounds = CodexWindowTracker.axFrame(window), let pane = CodexUI.exactConversation(in: window, title: request.chatTitle) else { return nil }
        let located = CodexUI.Cache.current(window: window, models: models, forceRefresh: true)
        guard let composer = located.composer, let button = located.modelButton,
              CodexUI.isInConversation(composer, pane: pane), CodexUI.isInConversation(button, pane: pane),
              let draft = CodexUI.composerText(composer) else { return nil }
        self.request = request; self.models = models; self.codex = codex; self.started = started
        self.app = app; self.window = window; self.pane = pane; self.bounds = bounds
        self.composer = composer; self.button = button; self.buttonTitle = AX.title(button); self.draft = draft
    }

    var controls: VoiceSetupOperation.Controls {
        .init(isCurrent: { self.boundCallCurrent() },
              inspect: { self.inspect() }, selectModel: { self.selectModel($0) },
              selectReasoning: { self.selectReasoning(model: $0, effort: $1) }, selectSpeed: { self.selectSpeed($0) })
    }

    private func fastCurrent() -> Bool {
        request.isCurrent && codex.isActive && !Keyboard.userInteracted(since: started)
            && AX.title(window) == request.chatTitle
            && (AX.attribute(app, kAXFocusedWindowAttribute) as AXUIElement?).map { CFEqual($0, window) } == true
    }

    private func boundCallCurrent() -> Bool {
        fastCurrent() && HChatVoiceIdentity.matches(request.identityRequest) && fastCurrent()
            && CodexUI.exactConversation(in: window, title: request.chatTitle).map { CFEqual($0, pane) } == true
    }

    private func refresh() -> CurrentSelection? {
        guard fastCurrent() else { return nil }
        let located = CodexUI.Cache.current(window: window, models: models, forceRefresh: true)
        guard let composer = located.composer, let button = located.modelButton,
              CodexUI.isInConversation(composer, pane: pane), CodexUI.isInConversation(button, pane: pane),
              CodexUI.composerText(composer) == draft else { return nil }
        self.composer = composer; self.button = button; self.buttonTitle = AX.title(button)
        let selection = CurrentModelMatcher.selection(forButtonTitle: buttonTitle, among: models)
        guard selection.modelID != nil, selection.effort != nil else { return nil }
        let value = CurrentSelection(modelID: selection.modelID, effort: selection.effort,
                                     speedIconVisible: CodexUI.showsSpeedIcon(button))
        self.selection = value
        return value
    }

    private func ownsDraft() -> Bool {
        fastCurrent() && CodexUI.isInConversation(composer, pane: pane) && CodexUI.composerText(composer) == draft
    }

    private func trigger() -> AXUIElement? {
        guard ownsDraft() else { return nil }
        return CodexUI.speedMenuButton(original: button, title: buttonTitle, pane: pane)
    }

    private func inspect() -> VoiceSetupOperation.Reading? {
        guard let before = refresh() else { return nil }
        let speed = CodexSpeedMenu.inspect(in: window, trigger: { self.trigger() }, ownsComposer: { self.ownsDraft() }, stillCurrent: { self.request.isCurrent })
        guard case .selected(let tier) = speed, let after = refresh(), before.modelID == after.modelID,
              before.effort == after.effort, let model = after.modelID, let reasoning = after.effort else {
            Log.info("voice-setup request=\(request.requestId) phase=native-read result=unconfirmed")
            return nil
        }
        let value = VoiceSetupOperation.Reading(model: model, reasoning: reasoning, speed: tier)
        if baseline == nil { baseline = value }
        return value
    }

    private func selectModel(_ target: CodexModel) -> Bool {
        guard let before = refresh(), before.modelID == baseline?.model, before.effort == baseline?.reasoning else { return false }
        let original = composer
        let ownership = ModelSwitcher.Ownership(owns: { window, composer in
            self.fastCurrent() && CFEqual(window, self.window) && CFEqual(composer, original)
                && CodexUI.isInConversation(composer, pane: self.pane)
        }, mayChoose: { self.boundCallCurrent() })
        let result = ModelSwitcher.performSwitch(to: target, allModels: models, codex: codex,
            attempt: String(request.requestId.uuidString.prefix(8)), retriesRemaining: 0, ownership: ownership)
        switch result {
        case .requested, .alreadyCurrent, .switched:
            // The existing compound-action readiness poll is needed only for this confirmed receipt, never ordinary model buttons. — GPT-6.1 Sol
            return ModelSwitcher.poll(timeout: 0.6) {
                self.refresh()?.modelID == target.id ? true : nil
            } == true
        case .failed, .cancelledForTyping: return false
        }
    }

    private func selectReasoning(model: String, effort: String) -> Bool {
        guard let selection = refresh(), selection.modelID == model,
              let target = models.first(where: { $0.id == model }) else { return false }
        return ReasoningSwitcher.selectOwnedVoiceEffort(effort, model: target, selection: selection,
            composer: composer, codex: codex, owns: { self.ownsDraft() && HChatVoiceIdentity.matches(self.request.identityRequest) && self.ownsDraft() })
    }

    private func selectSpeed(_ tier: ResponseSpeed) -> Bool {
        guard refresh() != nil else { return false }
        switch CodexSpeedMenu.select(tier, in: window, trigger: { self.trigger() }, readOnly: false,
            ownsComposer: { self.ownsDraft() }, maySelect: {
                HChatVoiceIdentity.matches(self.request.identityRequest) && self.ownsDraft()
            }, stillCurrent: { self.request.isCurrent }) {
        case .applied, .alreadySelected: return true
        case .refused: return false
        }
    }
}
