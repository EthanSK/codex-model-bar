import AppKit
import CodexModelBarCore
import CodexNativeControls

// Keep Codex targeting and the original settings local to Model Bar. — GPT-6.3 Astra
extension ArrowScroll {
    static let title = "Scroll with both ⌘ keys and the arrow keys"
    static let preference = "scrollChatWithLeftCommand"
    static let tiersPreference = "speedUpRepeatedArrowHolds"
    static let accelerationPreference = "accelerateHeldArrows"
    /// A tall summary panel can cover the entire right margin. Prefer the gutter
    /// between the message rail and transcript, and check the actual hit before
    /// sending any wheel events. Found with Claude Fable 5.2 and fixed by GPT-6.3 Astra.
    static func anchors(window: CGRect, pane: CGRect, input: CGRect) -> [CGPoint] {
        guard PaneClickFocus.isInside(pane, outer: window), pane.width >= 120,
              !input.isEmpty, pane.contains(CGPoint(x: input.midX, y: input.midY)),
              input.minY - pane.minY >= 100 else { return [] }
        let y = (pane.minY + input.minY) / 2
        var columns = [min(pane.maxX - 20, input.maxX + 16)]
        if input.minX - pane.minX >= 80 { columns.append(input.minX - 16) }
        // Narrow panes may have no spare gutter.
        columns.append(pane.minX + pane.width / 3)
        return columns.map { CGPoint(x: $0, y: y) }.filter { pane.contains($0) && window.contains($0) }
    }

    /// Chromium can return the window before it resolves the element at a new point.
    /// Give each column a few animation frames without blocking the key callback.
    struct Aim {
        enum Result: Equatable { case pending, verified(CGPoint), blocked }
        private var index = 0
        private var firstCheck: TimeInterval?
        private var confirmed: CGPoint?

        mutating func check(_ points: [CGPoint], at now: TimeInterval, revalidate: Bool,
                            hitsConversation: (CGPoint) -> Bool) -> Result {
            if let confirmed, !revalidate { return .verified(confirmed) }
            confirmed = nil
            guard points.indices.contains(index) else { return .blocked }
            let point = points[index]
            if hitsConversation(point) {
                firstCheck = nil
                confirmed = point
                return .verified(point)
            }
            if let firstCheck, now - firstCheck >= 0.05 {
                self.firstCheck = nil
                index += 1
                if index == points.count { return .blocked }
            } else if firstCheck == nil {
                firstCheck = now
            }
            return .pending
        }
    }
}
