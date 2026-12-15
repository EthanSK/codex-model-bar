import AppKit
import CodexNativeControls
import os

/// Read only geometry and control identity. A key delivered to Agent Flow's
/// nonactivating typing box still belongs to the focused Codex pane. — GPT-6.3 Astra
struct ArrowScrollTarget {
    struct Context {
        let pid: pid_t
        let flowPID: pid_t?
        let window: CGWindowID
        let bounds: CGRect
        let visibleInput: ComposerOutline.VisibleInput

        // A live editor wins even if the outline is off or still on the previous
        // pane. Page-level focus requires independent proof on the exact input.
        // Found by GPT-6.3 Astra and Claude Opus 5.5. Fixed by GPT-6.3 Astra.
        func candidate(focus: AXUIElement?, role: String?, known: AXUIElement?,
                       isFocused: (AXUIElement) -> Bool) -> AXUIElement? {
            if let focus, role == kAXTextAreaRole as String { return focus }
            guard focus == nil || role.map(CodexComposerFocus.isFocusContainer) == true,
                  let known, isFocused(known) else { return nil }
            return known
        }
    }

    let input: AXUIElement
    let region: AXUIElement
    let points: [CGPoint]
    let recipient: pid_t
    let window: CGWindowID
    let bounds: CGRect

    enum Miss: String, Error {
        case busy, timeout, keyboardOwner, flowEditor, window, focus, composer, conversation, geometry
    }

    /// A brief unreadable AX result used to kill an entire held press. Pause
    /// without posting, then require the original target again. An explicit
    /// mismatch ends the hold immediately. Found by GPT-6.3 Astra and Claude
    /// Opus 5.5. Fixed by GPT-6.3 Astra.
    struct Hold {
        enum Decision { case resume, pause, stop }
        private(set) var pausedAt: TimeInterval?
        private var initialOutline: AXUIElement?

        init(outline: AXUIElement? = nil) { initialOutline = outline }

        // A direct focus check can be newer than the paint on the first frame.
        // Once the outline moves, never coast on the previous pane's 100 ms proof.
        // Found and fixed by GPT-6.3 Astra.
        mutating func allows(_ outline: AXUIElement?, for input: AXUIElement) -> Bool {
            if let outline, !CFEqual(outline, input) {
                return initialOutline.map { CFEqual($0, outline) } == true
            }
            initialOutline = nil
            return true
        }

        mutating func check(_ result: Result<ArrowScrollTarget, Miss>, against target: ArrowScrollTarget,
                            at now: TimeInterval, released: Bool) -> Decision {
            if let pausedAt, released || now - pausedAt >= 0.25 { return .stop }
            switch result {
            case .success(let fresh):
                guard target.matches(fresh) else { return .stop }
                pausedAt = nil
                return .resume
            case .failure(.busy), .failure(.timeout), .failure(.keyboardOwner):
                guard !released else { return .stop }
                if pausedAt == nil { pausedAt = now }
                return .pause
            case .failure: return .stop
            }
        }
    }

    /// The system-wide keyboard owner query can outlive the per-element AX
    /// timeout. Give the event tap a hard limit without changing AX timeouts
    /// for other controls. Never enqueue a backlog or use a late answer.
    /// Found by GPT-6.3 Astra and Claude Opus 5.5. Fixed by GPT-6.3 Astra.
    final class Resolver {
        private let available = DispatchSemaphore(value: 1)

        func resolve(_ context: Context) -> Result<ArrowScrollTarget, Miss> {
            bounded { deadline in ArrowScrollTarget.read(context, deadline: deadline) }
        }

        func bounded(_ lookup: @escaping (TimeInterval) -> Result<ArrowScrollTarget, Miss>) -> Result<ArrowScrollTarget, Miss> {
            guard available.wait(timeout: .now()) == .success else { return .failure(.busy) }
            let timeout = 0.06
            let deadline = ProcessInfo.processInfo.systemUptime + timeout
            let end = DispatchTime.now() + timeout
            let answer = OSAllocatedUnfairLock<Result<ArrowScrollTarget, Miss>>(initialState: .failure(.timeout))
            let read = DispatchWorkItem { [available] in
                defer { available.signal() }
                guard ProcessInfo.processInfo.systemUptime < deadline else { return }
                let result = lookup(deadline)
                answer.withLock { $0 = result }
            }
            DispatchQueue.global(qos: .userInteractive).async(execute: read)
            guard read.wait(timeout: end) == .success, ProcessInfo.processInfo.systemUptime < deadline
            else { return .failure(.timeout) }
            return answer.withLock { $0 }
        }
    }

    private static func read(_ context: Context, deadline: TimeInterval) -> Result<Self, Miss> {
        var reader = Reader(deadline: deadline)
        // Nonactivating panels can own the keyboard while Codex stays frontmost.
        // Never infer the recipient from the foreground app. — GPT-6.3 Astra
        guard let recipient = AX.keyboardOwnerPID() else { return .failure(.keyboardOwner) }
        if recipient != context.pid {
            guard recipient == context.flowPID,
                  let editor = reader.element(AXUIElementCreateApplication(recipient), kAXFocusedUIElementAttribute),
                  reader.string(editor, kAXRoleAttribute) == kAXTextAreaRole as String,
                  reader.string(editor, kAXDescriptionAttribute) == "Type in dictation"
                    || reader.string(editor, kAXTitleAttribute) == "Type in dictation" else { return .failure(.flowEditor) }
        }
        let app = AXUIElementCreateApplication(context.pid)
        guard let current = reader.element(app, kAXFocusedWindowAttribute),
              let frame = reader.frame(current), CodexWindowTracker.sameFrame(frame, context.bounds) else { return .failure(.window) }
        let focus = reader.element(app, kAXFocusedUIElementAttribute)
        let knownInput = context.visibleInput.current
        reader.shared = knownInput
        let role = focus.map { reader.string($0, kAXRoleAttribute) }
        guard let input = context.candidate(focus: focus, role: role, known: knownInput,
                                            isFocused: { reader.live($0) && AX.isFocused($0) })
        else { return .failure(.focus) }
        guard reader.live(input), AX.attribute(input, kAXExpandedAttribute) as Bool? != true,
              let window = reader.element(input, kAXWindowAttribute), CFEqual(current, window),
              let inputFrame = reader.frame(input), let parent = reader.element(input, kAXParentAttribute),
              reader.live(parent) else { return .failure(.composer) }
        let classes: [String] = AX.attribute(parent, "AXDOMClassList") ?? []
        guard CodexComposerFocus.isKnownComposerContainer(classes)
                || reader.string(input, kAXDescriptionAttribute) == "Work with Codex"
                || knownInput.map({ CFEqual($0, input) }) == true else { return .failure(.composer) }

        var node: AXUIElement? = parent
        for _ in 0..<48 {
            guard let next = node, reader.live(next), !CFEqual(next, window) else { return .failure(.conversation) }
            if reader.string(next, kAXSubroleAttribute) == "AXLandmarkRegion",
               reader.string(next, kAXDescriptionAttribute) == "Conversation" {
                guard let pane = reader.frame(next), ProcessInfo.processInfo.systemUptime < deadline else { return .failure(.geometry) }
                let points = ArrowScroll.anchors(window: frame, pane: pane, input: inputFrame)
                guard !points.isEmpty else { return .failure(.geometry) }
                return .success(Self(input: input, region: next, points: points, recipient: recipient, window: context.window, bounds: context.bounds))
            }
            node = reader.element(next, kAXParentAttribute)
        }
        return .failure(.conversation)
    }

    func matches(_ target: Self) -> Bool {
        window == target.window && bounds == target.bounds && recipient == target.recipient
            && CFEqual(input, target.input) && CFEqual(region, target.region)
    }

    func hitsConversation(_ point: CGPoint, pid: pid_t) -> Bool {
        let reader = Reader(deadline: ProcessInfo.processInfo.systemUptime + 0.015)
        return reader.hitsConversation(point, app: AXUIElementCreateApplication(pid), region: region)
    }

    /// Bound the walk as well as each AX request, including Chromium stalls. — GPT-6.3 Astra
    private struct Reader {
        let deadline: TimeInterval
        var shared: AXUIElement?

        func live(_ node: AXUIElement) -> Bool {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { return false }
            // Never mutate the outline's own element timeout. The independent
            // resolver deadline still applies. Found by Claude Opus 5.5. Fixed by GPT-6.3 Astra.
            return node === shared || AXUIElementSetMessagingTimeout(node, Float(min(remaining, 0.02))) == .success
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
