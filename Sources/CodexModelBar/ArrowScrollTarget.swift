import AppKit
import CodexNativeControls

/// Read only geometry and control identity. A key delivered to Agent Flow's
/// nonactivating typing box still belongs to the focused Codex pane. — GPT-6.3 Astra
struct ArrowScrollTarget {
    struct Context {
        let pid: pid_t
        let flowPID: pid_t?
        let window: CGWindowID
        let bounds: CGRect
        let knownInput: AXUIElement?
    }

    let input: AXUIElement
    let region: AXUIElement
    let points: [CGPoint]
    let recipient: pid_t
    let window: CGWindowID
    let bounds: CGRect

    static func resolve(_ context: Context) -> Self? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.06
        let reader = Reader(deadline: deadline)
        // Nonactivating panels can own the keyboard while Codex stays frontmost.
        // Never infer the recipient from the foreground app. — GPT-6.3 Astra
        guard let recipient = AX.keyboardOwnerPID() else { return nil }
        if recipient != context.pid {
            guard recipient == context.flowPID,
                  let editor = reader.element(AXUIElementCreateApplication(recipient), kAXFocusedUIElementAttribute),
                  reader.string(editor, kAXRoleAttribute) == kAXTextAreaRole as String,
                  reader.string(editor, kAXDescriptionAttribute) == "Type in dictation"
                    || reader.string(editor, kAXTitleAttribute) == "Type in dictation" else { return nil }
        }
        let app = AXUIElementCreateApplication(context.pid)
        guard let current = reader.element(app, kAXFocusedWindowAttribute),
              let frame = reader.frame(current), CodexWindowTracker.sameFrame(frame, context.bounds) else { return nil }
        let focus = reader.element(app, kAXFocusedUIElementAttribute)
        let input: AXUIElement
        var borrowed: AXUIElement?
        defer { if let borrowed { AXUIElementSetMessagingTimeout(borrowed, 0) } }
        if let focus, reader.string(focus, kAXRoleAttribute) == kAXTextAreaRole as String {
            input = focus
        } else {
            // Chromium can omit its focused element. Only reuse an identified input
            // with live focus in this same window, never a pane chosen by position.
            guard let known = context.knownInput,
                  focus.map({ ["AXWebArea", "AXGroup", "AXWindow"].contains(reader.string($0, kAXRoleAttribute)) }) ?? true else { return nil }
            borrowed = known
            guard reader.live(known), AX.isFocused(known) else { return nil }
            input = known
        }
        guard reader.live(input), AX.attribute(input, kAXExpandedAttribute) as Bool? != true,
              let window = reader.element(input, kAXWindowAttribute), CFEqual(current, window),
              let inputFrame = reader.frame(input), let parent = reader.element(input, kAXParentAttribute),
              reader.live(parent) else { return nil }
        let classes: [String] = AX.attribute(parent, "AXDOMClassList") ?? []
        guard CodexComposerFocus.isKnownComposerContainer(classes)
                || reader.string(input, kAXDescriptionAttribute) == "Work with Codex"
                || context.knownInput.map({ CFEqual($0, input) }) == true else { return nil }

        var node: AXUIElement? = parent
        for _ in 0..<48 {
            guard let next = node, reader.live(next), !CFEqual(next, window) else { return nil }
            if reader.string(next, kAXSubroleAttribute) == "AXLandmarkRegion",
               reader.string(next, kAXDescriptionAttribute) == "Conversation" {
                guard let pane = reader.frame(next), ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                let points = ArrowScroll.anchors(window: frame, pane: pane, input: inputFrame)
                guard !points.isEmpty else { return nil }
                return Self(input: input, region: next, points: points, recipient: recipient, window: context.window, bounds: context.bounds)
            }
            node = reader.element(next, kAXParentAttribute)
        }
        return nil
    }

    func matches(_ target: Self) -> Bool {
        window == target.window && bounds == target.bounds && recipient == target.recipient && points == target.points
            && CFEqual(input, target.input) && CFEqual(region, target.region)
    }

    func hitsConversation(_ point: CGPoint, pid: pid_t) -> Bool {
        let reader = Reader(deadline: ProcessInfo.processInfo.systemUptime + 0.015)
        return reader.hitsConversation(point, app: AXUIElementCreateApplication(pid), region: region)
    }

    /// Bound the walk as well as each AX request, including Chromium stalls. — GPT-6.3 Astra
    private struct Reader {
        let deadline: TimeInterval

        func live(_ node: AXUIElement) -> Bool {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            return remaining > 0 && AXUIElementSetMessagingTimeout(node, Float(min(remaining, 0.02))) == .success
        }

        func element(_ node: AXUIElement, _ name: String) -> AXUIElement? {
            live(node) ? AX.attribute(node, name) : nil
        }

        func string(_ node: AXUIElement, _ name: String) -> String {
            live(node) ? AX.string(node, name) : ""
        }

        func frame(_ node: AXUIElement) -> CGRect? {
            live(node) ? CodexWindowTracker.axFrame(node) : nil
        }

        /// Ask the same app that receives the wheel. A floating Agent Flow
        /// editor can cover part of the window without receiving the wheel.
        /// Never rely on a panel name, chat title or transcript text. — GPT-6.3 Astra
        func hitsConversation(_ point: CGPoint, app: AXUIElement, region: AXUIElement) -> Bool {
            var hit: AXUIElement?
            guard live(app), AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success
            else { return false }
            for _ in 0..<48 {
                guard let node = hit else { break }
                if CFEqual(node, region) { return true }
                let role = string(node, kAXRoleAttribute)
                if role.isEmpty || role == "AXWindow" || role == "AXWebArea" || role == "AXScrollArea" { break }
                hit = element(node, kAXParentAttribute)
            }
            return false
        }
    }
}
