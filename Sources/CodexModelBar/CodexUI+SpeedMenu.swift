import ApplicationServices

extension CodexUI {
    /// Extracted from ModelSwitcher.performVoiceSpeed's trigger: Codex can remount or rename its open popup. — GPT-6.1 Sol
    static func speedMenuButton(original: AXUIElement, title modelTitle: String, pane: AXUIElement) -> AXUIElement? {
        func matches(_ node: AXUIElement) -> Bool {
            guard AX.role(node) == kAXPopUpButtonRole as String else { return false }
            let title = AX.title(node)
            return title == modelTitle || title == "Select effort"
        }
        if matches(original), isInConversation(original, pane: pane) { return original }
        let buttons = AX.all(in: pane, limit: 2_000, where: matches)
        return buttons.count == 1 ? buttons.first : nil
    }
}
