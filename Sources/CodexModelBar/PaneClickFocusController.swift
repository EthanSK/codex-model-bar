/*
 ============================================================================
 **MOVED FROM — MOVE HISTORY**
 2026-12-07: AgentFlow/scripts/codex-click-inspector/inspector.py (Codex click,
 highlight and app-return handling) and pane_focuser.py (focus renewal, caret,
 bounded recovery and exact remembered input). Native Swift port for Model Bar.
 New integration: reuse Model Bar's AX queue, yielding during existing waits;
 refuse startup until the legacy helper's Codex ownership is handed over.
 Claude handling stays with the old helper. No paste or destination IPC changes.
 Task: 01a250e2-0e71-7581-9664-340fb0c2b7e3. — GPT-6.1 Sol
 ============================================================================
 */
import AppKit
import ApplicationServices
import CodexModelBarCore

/// Ethan's “click thing”: focus only the composer proven by the clicked Conversation.
/// Moved from Agent Flow's codex-click-inspector (inspector.py / pane_focuser.py),
/// preserving its selection timing and exact-input return behaviour. No paste, keys or app activation. — GPT-6.1 Sol
final class PaneClickFocusController {
    private struct ReadPath {
        let elements: [AXUIElement]
        let window: AXUIElement
        let proof: PaneClickFocus.Path
    }
    private struct Request {
        let revision: UInt
        let keys: UInt32
        let pid: pid_t
        let point: CGPoint
        let clickCount: Int
        let dragPoints: CGFloat
        let flowStopRevision: UInt? // The old helper admits Flow state after its initial AX samples, not at mouse-up. Found and fixed by GPT-6.1 Sol.
        var appReturn = false // The old helper's app-return current() also vetoed a pending or held mouse press at every restore boundary, through the final write and verification (inspector.py 845–847); a press can begin before its monitor callback advances `revision`. Audit PF3. — Claude Opus 5.5
        var highlight: Bool { PaneClickFocus.isHighlight(clickCount: clickCount, dragPoints: dragPoints) }
    }
    private struct Target {
        let input: AXUIElement
        let conversation: AXUIElement
        let frame: CGRect
        let window: AXUIElement
        let pid: pid_t
        let pane: String
    }

    private var mouseTap: MouseTap? // The old helper's one listen-only session tap: it sees every process's presses, Model Bar's own panels included, and reports when macOS disables it. Replaces the AppKit global+local monitor pair. — Claude Opus 5.5
    private var healthTimer: Timer?
    private var tapRetryAt: TimeInterval = 0
    private var tapRetryDelay: TimeInterval = 5 // inspector.py 371 and 440–443: retry after 5 s, doubling to 60 s while the tap cannot be created.
    private var workspaceObservers: [NSObjectProtocol] = []
    private var flowObservers: [NSObjectProtocol] = []
    private var revision: UInt = 0
    private var lastCancelledHighlight: UInt?
    private var mouseDown: CGPoint?
    private var flow = PaneClickFocus.FlowActivity()
    private var flowEpoch: UInt { flow.epoch }
    private var remembered: Target? // AX.queue owns this exact input reference; no text, rectangles learned from clicks, or disk history.

    deinit { healthTimer?.invalidate() } // The run loop retains its timer; releasing a controller must stop its otherwise idle health callback too.

    func start() {
        precondition(Thread.isMainThread)
        guard workspaceObservers.isEmpty else { return }
        guard !Self.legacyHelperOwnsCodex() else {
            Log.info("pane-focus startup=held reason=legacy-helper-owns-codex")
            return // The old LaunchAgent is switched to --no-codex-focus before this app is restarted for the handover.
        }
        guard Self.importedPreference(in: .standard) else {
            Log.info("pane-focus startup=held reason=preserved-user-opt-out")
            return
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification,
                     NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] in self?.workspaceChanged($0) })
        }
        for name in Self.flowNames {
            flowObservers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil,
                                                                                     queue: .main) { [weak self] in self?.flowChanged($0) })
        }
        rearmMonitor(reason: "startup")
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.healthTick() } // The old helper's 5 s health timer, in common modes (inspector.py 392–394).
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
        Log.info("pane-focus startup=enabled owner=model-bar")
    }

    func stop() {
        precondition(Thread.isMainThread)
        revision &+= 1
        healthTimer?.invalidate()
        healthTimer = nil
        mouseTap?.close()
        mouseTap = nil
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
        flowObservers.forEach(DistributedNotificationCenter.default().removeObserver)
        flowObservers.removeAll()
        AX.queue.async { [weak self] in self?.remembered = nil }
    }

    /// The old helper's reconnect (inspector.py 412–447): cancel captured work, replace the one tap, and back off while creation fails. Never prompts for permission. — Claude Opus 5.5
    private func rearmMonitor(reason: String) {
        revision &+= 1
        mouseDown = nil
        mouseTap?.close()
        let tap = MouseTap { [weak self] type, event in self?.mouseEvent(type, event) }
        if tap.start() {
            (tapRetryAt, tapRetryDelay) = (0, 5)
        } else {
            tapRetryAt = ProcessInfo.processInfo.systemUptime + tapRetryDelay
            tapRetryDelay = min(60, tapRetryDelay * 2)
        }
        mouseTap = tap
        Log.info("pane-focus listener=\(tap.isOpen ? "installed" : "unavailable") reason=\(reason)")
    }

    /// The old helper's tap checks on its 5 s health tick (inspector.py 482–492). Its control-reply and Python-exception checks guarded a separate helper process and have no in-process equivalent. — Claude Opus 5.5
    private func healthTick() {
        if let tap = mouseTap, !tap.isOpen, ProcessInfo.processInfo.systemUptime >= tapRetryAt { rearmMonitor(reason: "mouse-listener-unavailable") }
        if let tap = mouseTap, tap.isOpen, !tap.enabled {
            revision &+= 1 // Clicks may have been missed while it was disabled.
            mouseDown = nil
            tap.enable()
            if !tap.enabled { rearmMonitor(reason: "mouse-listener-disabled") }
        }
        if let tap = mouseTap, tap.isOpen, tap.clicksStalled() { rearmMonitor(reason: "mouse-clicks-stopped-arriving") }
    }

    /// The one click route (inspector.py mouse_event 450–465): tap-disabled events and right/other presses cancel pending work; left presses keep the existing click handling. — Claude Opus 5.5
    private func mouseEvent(_ type: CGEventType, _ tapEvent: CGEvent) {
        guard type == .leftMouseDown || type == .leftMouseUp else {
            revision &+= 1 // The old tap's disabled and right/other-down cancellation (inspector.py 453–456).
            mouseDown = nil
            return
        }
        guard let event = NSEvent(cgEvent: tapEvent) else { return } // inspector.py 459–461.
        guard let point = event.cgEvent?.location else { return }
        if event.type == .leftMouseDown {
            revision &+= 1
            mouseDown = point
            return
        }
        guard let down = mouseDown else { revision &+= 1; return }
        mouseDown = nil
        revision &+= 1
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == AppInfo.codexBundleID else { return } // As in the old helper, a press on Model Bar's own panel above Codex reaches the hit test below, whose owner check rejects it; a session tap has no documented own-process flag.
        let request = Request(revision: revision, keys: Self.keyCount, pid: app.processIdentifier, point: point,
                              clickCount: event.clickCount, dragPoints: hypot(point.x - down.x, point.y - down.y), flowStopRevision: nil)
        Log.info("pane-focus phase=click request=\(request.revision) highlight=\(request.highlight)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.readClick(request, attempt: 0) } // Existing renderer settle, not a new delay.
    }

    private func isCurrent(_ request: Request) -> Bool {
        let check = {
            let reason: String?
            if self.revision != request.revision { reason = "newer-click-or-app-event" }
            else if Self.keyCount != request.keys { reason = "newer-key" }
            else if request.highlight && !self.flow.permitsHighlight(capturedStopRevision: request.flowStopRevision) { reason = "flow-state-changed-after-admission" }
            else if NSWorkspace.shared.frontmostApplication?.processIdentifier != request.pid { reason = "foreground-changed" }
            else if request.appReturn && (self.mouseDown != nil || NSEvent.pressedMouseButtons != 0) { reason = "mouse-pressed-during-app-return" } // Native mask catches a press whose monitor callback has not run yet.
            else { reason = nil }
            if let reason, request.highlight, self.lastCancelledHighlight != request.revision {
                self.lastCancelledHighlight = request.revision
                Log.info("pane-focus phase=cancelled request=\(request.revision) reason=\(reason)")
            }
            return reason == nil
        }
        return Thread.isMainThread ? check() : DispatchQueue.main.sync(execute: check)
    }

    private func readClick(_ request: Request, attempt: Int) {
        guard isCurrent(request), AX.isTrusted else { return }
        AX.enqueueAction { [weak self] in
            guard let self, self.isCurrent(request) else { return }
            let app = self.application(request.pid)
            let hit = self.hitTest(request.point)
            let clicked = hit.flatMap { self.path($0, pid: request.pid) }
            if attempt < 3 && (hit == nil || clicked?.proof.isCoarseHit == true) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in self?.readClick(request, attempt: attempt + 1) }
                return
            }
            guard let clicked, let focused = self.focused(app), let focus = self.path(focused, pid: request.pid) else {
                self.traceSkip("initial-ax-read-unavailable", request: request); return
            }
            guard self.isFocused(focused, app: app), CFEqual(clicked.window, focus.window) else {
                self.traceSkip("initial-focus-or-window-changed", request: request); return
            }
            guard let plan = PaneClickFocus.plan(click: clicked.proof, focus: focus.proof, point: request.point) else {
                self.traceSkip("unproven-chat-hit click-pane=\(clicked.proof.pane ?? "unknown") focus-pane=\(focus.proof.pane ?? "unknown")", request: request); return
            }
            // Match the old helper's admission boundary after AX sampling. A mode Off before this point is baseline state, not cancellation of an already-admitted highlight. Found and fixed by GPT-6.1 Sol.
            let baseline = DispatchQueue.main.sync { (epoch: self.flowEpoch, stop: self.flow.stopRevision, active: self.hasActiveFlow) }
            let admitted = Request(revision: request.revision, keys: request.keys, pid: request.pid, point: request.point,
                                   clickCount: request.clickCount, dragPoints: request.dragPoints, flowStopRevision: baseline.stop)
            let delay = PaneClickFocus.highlightDelay(clickCount: request.clickCount, dragPoints: request.dragPoints, hasActiveFlow: baseline.active)
            let until = ProcessInfo.processInfo.systemUptime + delay
            Log.info("pane-focus phase=planned request=\(request.revision) from=\(focus.proof.pane ?? "unknown") pane=\(plan.pane) highlight=\(request.highlight) delay-ms=\(Int(delay * 1000))")
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isCurrent(admitted) else { return }
                self.waitForHighlight(admitted, plan: plan, window: focus.window, epoch: baseline.epoch,
                                      idle: !baseline.active, until: until)
            }
        }
    }

    private func waitForHighlight(_ request: Request, plan: PaneClickFocus.Plan, window: AXUIElement,
                                  epoch: UInt, idle: Bool, until: TimeInterval) {
        guard isCurrent(request) else { return }
        if request.highlight, flowEpoch != epoch {
            guard idle, hasActiveFlow else {
                traceSkip("flow-epoch-changed-during-active-wait", request: request); return // A stop must not redirect Agent Flow's auto-send Return into a different input.
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.hasActiveFlow, self.isCurrent(request) else { return }
                // Recording plus typing emits two starts; like the old helper, accept both while the same session remains active.
                self.beginFocus(request, plan: plan, window: window, epoch: self.flowEpoch)
            }
            return
        }
        let remaining = until - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + min(0.025, remaining)) { [weak self] in
                self?.waitForHighlight(request, plan: plan, window: window, epoch: epoch, idle: idle, until: until)
            }
        } else {
            beginFocus(request, plan: plan, window: window, epoch: epoch)
        }
    }

    private func beginFocus(_ request: Request, plan: PaneClickFocus.Plan, window: AXUIElement, epoch: UInt) {
        guard isCurrent(request) else { return }
        guard !request.highlight || epoch == flowEpoch else {
            traceSkip("flow-epoch-changed-before-focus", request: request); return
        }
        AX.enqueueAction { [weak self] in
            guard let self, self.isCurrent(request) else { return }
            let app = self.application(request.pid)
            guard let initial = self.focused(app), self.sameWindow(initial, window) else {
                self.traceSkip("focus-or-window-unavailable-after-wait", request: request); return
            }
            let role = AX.role(initial)
            if ["AXTextArea", "AXTextField", "AXComboBox"].contains(role) {
                guard self.isComposer(initial), self.selectionLength(initial) == 0 else {
                    self.traceSkip("other-editor-or-draft-selection", request: request); return
                }
            }
            // The Python writer re-found the measured Conversation after waiting. Keeping its earlier AX object could drop a highlight if Codex rebuilt that wrapper. Same window/pane/frame proof still applies. Found and fixed by GPT-6.1 Sol.
            guard let conversation = self.freshConversation(initial: initial, request: request, plan: plan, window: window) else {
                self.traceSkip("measured-conversation-unavailable-after-wait", request: request); return
            }
            guard let input = self.findInput(conversation, frame: plan.frame), self.sameWindow(input, window),
                  self.isCurrent(request), self.isFocused(initial, app: app), self.sameWindow(conversation, window) else {
                self.traceSkip("pane-input-or-focus-changed-during-lookup", request: request); return
            }
            let target = Target(input: input, conversation: conversation, frame: plan.frame, window: window, pid: request.pid, pane: plan.pane)
            if CFEqual(initial, input) {
                guard self.selectionLength(input) == 0, self.setFocused(conversation) else { return }
                // Chromium ignores AXFocused=false. Renew through this exact Conversation, as the existing helper does.
                self.verify(conversation, target: target, request: request, onlyOtherAllowed: input) { [weak self] in self?.focusInput(target, request: request) }
            } else {
                self.focusInput(target, request: request)
            }
        }
    }

    private func freshConversation(initial: AXUIElement, request: Request, plan: PaneClickFocus.Plan, window: AXUIElement) -> AXUIElement? {
        func matching(_ candidate: AXUIElement) -> AXUIElement? {
            guard let path = self.path(candidate, pid: request.pid), CFEqual(path.window, window),
                  let index = path.proof.conversationIndex(matching: plan, window: CFHash(window)) else { return nil }
            return path.elements[index]
        }
        if let region = matching(initial) { return region }
        guard isCurrent(request) else { return nil }
        guard let hit = hitTest(request.point) else { return nil }
        return matching(hit)
    }

    private func traceSkip(_ reason: String, request: Request) {
        if request.highlight { Log.info("pane-focus phase=skipped request=\(request.revision) reason=\(reason)") }
    }

    private func focusInput(_ target: Target, request: Request) {
        guard isCurrent(request), sameWindow(target.input, target.window), setFocused(target.input) else { return }
        verify(target.input, target: target, request: request) { [weak self] in
            guard let self else { return }
            let caret = self.placeCaret(target, request: request)
            Log.info("pane-focus phase=focused request=\(request.revision) pane=\(target.pane) input=\(CFHash(target.input)) verified=true caret=\(caret)")
            self.laterRead(request, delay: 0.6) { [weak self] in self?.checkHeld(target, request: request) }
        }
    }

    /// Each verification read runs separately on the existing AX queue; 300 ms/3 s selection waits and 600 ms hold checks never block other Model Bar controls. — GPT-6.1 Sol
    /// `onlyOtherAllowed` is only for the Conversation reset, which stops on anything but the input it is leaving. Ordinary write, recovery and app-return confirmation keep re-reading for 200 ms through unreadable or intermediate focus, as pane_focuser.py 193–210, 270–279 and 113–118 do; Chromium can expose the target Conversation before its composer. Audit PF1. — Claude Opus 5.5
    private func verify(_ element: AXUIElement, target: Target, request: Request, onlyOtherAllowed: AXUIElement? = nil,
                        until: TimeInterval = ProcessInfo.processInfo.systemUptime + 0.2, success: @escaping () -> Void) {
        guard isCurrent(request), sameWindow(target.input, target.window) else { return }
        let actual = focused(application(target.pid))
        if let actual, CFEqual(actual, element) { success(); return }
        let keepsReading = onlyOtherAllowed.map { other in actual.map { CFEqual($0, other) } ?? false } ?? true // Reset keeps pane_focuser.py 175–186: an unreadable or different focus ends it.
        guard keepsReading, ProcessInfo.processInfo.systemUptime < until else {
            Log.info("pane-focus phase=verify request=\(request.revision) pane=\(target.pane) verified=false")
            return
        }
        laterRead(request, delay: 0.025) { [weak self] in
            self?.verify(element, target: target, request: request, onlyOtherAllowed: onlyOtherAllowed, until: until, success: success)
        }
    }

    private func checkHeld(_ target: Target, request: Request) {
        guard isCurrent(request), let actual = focused(application(target.pid)) else { return }
        if CFEqual(actual, target.input) {
            Log.info("pane-focus phase=held request=\(request.revision) pane=\(target.pane) verified=true")
            return
        }
        // One recovery only for the observed failure where this same Conversation takes focus back; never a loop or another editor.
        let measured = { self.isConversation(target.conversation) && self.frame(target.conversation) == target.frame } // pane_focuser.py is_region, checked before the lookup and again before the write (259, 265). Audit PF5.
        guard CFEqual(actual, target.conversation), sameWindow(target.conversation, target.window),
              measured(), let input = findInput(target.conversation, frame: target.frame),
              CFEqual(input, target.input), selectionLength(input) == 0, isCurrent(request),
              isFocused(target.conversation, app: application(target.pid)), sameWindow(target.input, target.window),
              measured(), setFocused(input) else { return }
        verify(input, target: target, request: request) { [weak self] in
            guard let self else { return }
            let caret = self.placeCaret(target, request: request)
            Log.info("pane-focus phase=recovered-once request=\(request.revision) pane=\(target.pane) verified=true caret=\(caret)")
        }
    }

    private func laterRead(_ request: Request, delay: TimeInterval, action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard self?.isCurrent(request) == true else { return }
            AX.enqueueAction { [weak self] in if self?.isCurrent(request) == true { action() } }
        }
    }

    private func workspaceChanged(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if notification.name == NSWorkspace.didLaunchApplicationNotification, app?.bundleIdentifier == AppInfo.agentFlowBundleID {
            flow.reset()
            return
        }
        if [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification].contains(notification.name)
            || (notification.name == NSWorkspace.didLaunchApplicationNotification && app?.bundleIdentifier == AppInfo.codexBundleID) {
            rearmMonitor(reason: notification.name == NSWorkspace.didLaunchApplicationNotification ? "codex-launched"
                         : notification.name == NSWorkspace.didWakeNotification ? "wake" : "session-active")
            return
        }
        guard let app, app.bundleIdentifier == AppInfo.codexBundleID else { return }
        revision &+= 1
        let pid = app.processIdentifier
        let returning = notification.name == NSWorkspace.didActivateApplicationNotification
        let request = Request(revision: revision, keys: Self.keyCount, pid: pid, point: .zero, clickCount: 1, dragPoints: 0, flowStopRevision: flow.stopRevision,
                              appReturn: returning)
        AX.enqueueAction { [weak self] in
            guard let self else { return }
            if returning { self.restore(request) }
            else { self.remember(pid: pid) }
        }
    }

    private func remember(pid: pid_t) {
        remembered = nil
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != pid,
              let input = focused(application(pid)), isComposer(input),
              let path = path(input, pid: pid), let pane = path.proof.pane,
              let index = path.proof.nodes.firstIndex(where: \.isConversation), let frame = path.proof.nodes[index].frame,
              isFocused(input, app: application(pid)), NSWorkspace.shared.frontmostApplication?.processIdentifier != pid else { return }
        remembered = Target(input: input, conversation: path.elements[index], frame: frame, window: path.window, pid: pid, pane: pane)
    }

    private func restore(_ request: Request) {
        defer { remembered = nil } // Exactly one return attempt; never retain a closed/replaced input as a later fallback.
        guard let target = remembered, target.pid == request.pid, isCurrent(request), // `appReturn` makes every isCurrent here and in verify include the pressed-mouse veto.
              let initial = focused(application(request.pid)), sameWindow(initial, target.window),
              sameWindow(target.input, target.window), isComposer(initial) || isConversation(initial),
              conversation(around: target.input, frame: target.frame) != nil, isComposer(target.input), // Re-find the measured Conversation around the same input, as pane_focuser.py restore 101 does; a rebuilt wrapper alone must not block return. Audit PF2.
              isCurrent(request), isFocused(initial, app: application(request.pid)), sameWindow(target.input, target.window),
              !CFEqual(initial, target.input) else { return }
        if setFocused(target.input) {
            verify(target.input, target: target, request: request) {
                Log.info("pane-focus phase=restored pane=\(target.pane) verified=true") // No caret write on app return: preserve the draft's exact selection.
            }
        }
    }

    private func flowChanged(_ notification: Notification) {
        let name = notification.name.rawValue
        if notification.object as? String == "agent-flow-browser-playback" { return } // Same native broadcast tag as Agent Flow; playback ending must not release microphone capture protection.
        switch name {
        case "com.ethansk.voiceink.typingBoxKeyboardReturnOn": flow.receive(.typingStarted)
        case "com.ethansk.voiceink.typingBoxKeyboardReturnOff": flow.receive(.typingStopped)
        case "com.ethansk.voiceink.recordingStarted", "com.ethansk.voiceink.recordingCaptureStarted.v1": flow.receive(.recordingStarted)
        case "com.ethansk.voiceink.recordingStopped", "com.ethansk.voiceink.recordingCaptureStopped.v1",
             "com.ethansk.voiceink.recordingStoppedPreservingPlayback": flow.receive(.recordingStopped)
        default: return
        }
        Log.info("pane-focus phase=flow-state recording=\(flow.recording) typing-return=\(flow.typing) epoch=\(flow.epoch) stop=\(flow.stopRevision)")
    }

    private var hasActiveFlow: Bool {
        flow.isActive && !NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID).isEmpty
    }

    // MARK: - Bounded native reads; these run only on CodexAX.queue.

    /// Keep the existing z-order-aware hit test bounded without changing later outline, toolbar or window reads. — GPT-6.1 Sol
    private func hitTest(_ point: CGPoint) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.06)
        defer { AXUIElementSetMessagingTimeout(system, 0) } // The system object changes this whole process's default. A pane click previously left unrelated reads at 60 ms indefinitely; a busy-renderer experiment reproduced the resulting false read failures. Known from the migration audit; independently measured by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        return hit
    }

    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.06)
        return app
    }

    private func path(_ element: AXUIElement, pid: pid_t) -> ReadPath? {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.06) // Fresh references need their own limit now that the hit test no longer leaves a process-wide limit behind.
        let window: AXUIElement? = AX.role(element) == kAXWindowRole as String ? element : AX.attribute(element, kAXWindowAttribute)
        guard let window, let windowFrame = frame(window) else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.75
        var elements: [AXUIElement] = [], evidence: [PaneClickFocus.Node] = []
        var next: AXUIElement? = element, sawConversation = false
        for _ in 0..<48 {
            guard let node = next, ProcessInfo.processInfo.systemUptime < deadline,
                  !elements.contains(where: { CFEqual($0, node) }) else { break }
            AXUIElementSetMessagingTimeout(node, 0.06)
            let role = AX.role(node), subrole = AX.string(node, kAXSubroleAttribute)
            let conversation = isConversation(node)
            sawConversation = sawConversation || conversation
            let editable: Bool?
            if ["AXTextArea", "AXTextField", "AXComboBox"].contains(role) { editable = true }
            else { editable = AX.attribute(node, "AXEditable") ?? false }
            let classes: [String] = sawConversation && role == "AXGroup" ? AX.attribute(node, "AXDOMClassList") ?? [] : []
            elements.append(node)
            evidence.append(PaneClickFocus.Node(role: role, subrole: subrole, identifier: sawConversation ? AX.string(node, kAXIdentifierAttribute) : "",
                                               domIdentifier: sawConversation ? AX.string(node, "AXDOMIdentifier") : "", frame: elements.count == 1 || conversation ? frame(node) : nil,
                                               isConversation: conversation, isMainContent: classes.contains("@container/app-shell-main-content"),
                                               isEditable: editable))
            if role == kAXWindowRole as String { break }
            next = AX.parent(node)
        }
        return ReadPath(elements: elements, window: window,
                        proof: PaneClickFocus.Path(nodes: evidence, window: CFHash(window), windowFrame: windowFrame))
    }

    private func findInput(_ region: AXUIElement, frame regionFrame: CGRect) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(region, 0.06)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.5
        var stack = AX.children(region).map { ($0, 1) }, count = 0
        while let (node, depth) = stack.popLast(), count < 400, ProcessInfo.processInfo.systemUptime < deadline {
            count += 1
            AXUIElementSetMessagingTimeout(node, 0.06)
            if isComposer(node), let bounds = frame(node), PaneClickFocus.isInside(bounds, outer: regionFrame) { return node }
            if depth < 10 { stack.append(contentsOf: AX.children(node).map { ($0, depth + 1) }) }
        }
        return nil
    }

    private func frame(_ node: AXUIElement) -> CGRect? {
        AXUIElementSetMessagingTimeout(node, 0.06) // An app object's timeout does not apply to a newly copied window reference.
        guard let position: AXValue = AX.attribute(node, kAXPositionAttribute), let size: AXValue = AX.attribute(node, kAXSizeAttribute),
              AXValueGetType(position) == .cgPoint, AXValueGetType(size) == .cgSize else { return nil }
        var point = CGPoint.zero, dimensions = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &point), AXValueGetValue(size, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    /// The nearest ancestor that is a Conversation at the measured frame (pane_focuser.py `conversation` 219–234); never searches for another input. — Claude Opus 5.5
    private func conversation(around node: AXUIElement, frame measured: CGRect) -> AXUIElement? {
        var next: AXUIElement? = node
        for _ in 0..<48 {
            guard let current = next else { return nil }
            AXUIElementSetMessagingTimeout(current, 0.06)
            if isConversation(current), frame(current) == measured { return current }
            next = AX.parent(current)
        }
        return nil
    }
    private func sameWindow(_ node: AXUIElement, _ window: AXUIElement) -> Bool {
        guard let current: AXUIElement = AX.attribute(node, kAXWindowAttribute) else { return false }
        return CFEqual(current, window)
    }
    private func isConversation(_ node: AXUIElement) -> Bool {
        AX.string(node, kAXSubroleAttribute) == "AXLandmarkRegion" && AX.string(node, kAXDescriptionAttribute) == "Conversation"
    }
    private func isComposer(_ node: AXUIElement) -> Bool {
        AX.role(node) == kAXTextAreaRole as String && AX.string(node, kAXDescriptionAttribute) == "Work with Codex"
    }
    private func focused(_ app: AXUIElement) -> AXUIElement? {
        let focused: AXUIElement? = AX.attribute(app, kAXFocusedUIElementAttribute)
        if let focused { AXUIElementSetMessagingTimeout(focused, 0.06) }
        return focused
    }
    private func isFocused(_ node: AXUIElement, app: AXUIElement) -> Bool { focused(app).map { CFEqual($0, node) } ?? false }
    private func setFocused(_ node: AXUIElement) -> Bool {
        let error = AXUIElementSetAttributeValue(node, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        if error != .success { Log.info("pane-focus phase=write refused=\(error.rawValue)") }
        return error == .success
    }
    private func selectionLength(_ input: AXUIElement) -> CFIndex? {
        guard let value: AXValue = AX.attribute(input, kAXSelectedTextRangeAttribute), AXValueGetType(value) == .cfRange else { return nil }
        var range = CFRange()
        return AXValueGetValue(value, .cfRange, &range) ? range.length : nil
    }
    /// Puts a zero-length caret at the draft's end without reading its text, and returns the real outcome for the log (pane_focuser.py `place_caret` 306–332). — Claude Opus 5.5
    private func placeCaret(_ target: Target, request: Request) -> String {
        let exact = { self.isCurrent(request) && self.isFocused(target.input, app: self.application(target.pid)) && self.sameWindow(target.input, target.window) }
        guard exact() else { return "superseded" }
        guard let count: Int = AX.attribute(target.input, kAXNumberOfCharactersAttribute) else { return "length-unreadable" }
        var range = CFRange(location: count, length: 0)
        guard let value = AXValueCreate(.cfRange, &range) else { return "range-unavailable" }
        guard selectionLength(target.input) == 0 else { return "selection-present-or-unreadable" }
        guard exact() else { return "superseded" } // Codex can move focus during the reads above; the old setter's final predicate re-read exact focus and window (325–329). Audit PF4.
        let error = AXUIElementSetAttributeValue(target.input, kAXSelectedTextRangeAttribute as CFString, value)
        return error == .success ? "placed" : "refused-\(error.rawValue)" // Audit PF6: focus confirmation alone does not prove a caret.
    }

    static func legacyHelperOwnsCodex(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = home.appendingPathComponent("Library/LaunchAgents/com.ethansk.agentflow.codex-focus-helper.plist")
        guard FileManager.default.fileExists(atPath: path.path) else { return false }
        guard let data = try? Data(contentsOf: path),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let arguments = plist["ProgramArguments"] as? [String] else { return true } // Unreadable legacy ownership cannot authorize a second focus writer.
        return arguments.contains(where: { $0.hasSuffix("inspector.py") }) && !arguments.contains("--no-codex-focus")
    }

    static func legacyPreferenceAllowsFocus(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = home.appendingPathComponent("Library/Application Support/AgentFlow/CodexFocusHelper/live/preferences.json")
        guard FileManager.default.fileExists(atPath: path.path) else { return true }
        guard let data = try? Data(contentsOf: path), let preferences = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return preferences["paused"] as? Bool != true && preferences["focus_inputs"] as? Bool != false
    }

    /// Import the old choice once after ownership transfers; later changes to Claude's helper settings must not control Model Bar. — GPT-6.1 Sol
    static func importedPreference(in defaults: UserDefaults, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let key = "focusInputOnChatClick"
        if let saved = defaults.object(forKey: key) as? Bool { return saved }
        let enabled = legacyPreferenceAllowsFocus(home: home)
        defaults.set(enabled, forKey: key)
        return enabled
    }

    private static var keyCount: UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }
    private static let flowNames = ["com.ethansk.voiceink.typingBoxKeyboardReturnOn", "com.ethansk.voiceink.typingBoxKeyboardReturnOff",
                                    "com.ethansk.voiceink.recordingStarted", "com.ethansk.voiceink.recordingStopped",
                                    "com.ethansk.voiceink.recordingCaptureStarted.v1", "com.ethansk.voiceink.recordingCaptureStopped.v1",
                                    "com.ethansk.voiceink.recordingStoppedPreservingPlayback"]

    /// mouse_monitor.py ported: one listen-only session tap with the old mouse-only mask, owned by the main run loop. It never posts or consumes input, and a failed start stays closed for the caller's retry backoff. — Claude Opus 5.5
    private final class MouseTap {
        private var port: CFMachPort?
        private var source: CFRunLoopSource?
        private var health = PaneClickFocus.ClickHealth()
        private let onEvent: (CGEventType, CGEvent) -> Void

        init(onEvent: @escaping (CGEventType, CGEvent) -> Void) { self.onEvent = onEvent }
        deinit { close() } // The tap holds an unretained pointer to this object, so it must never outlive it.

        var isOpen: Bool { port != nil }
        var enabled: Bool { port.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false } // A valid native port as well as the enabled flag (mouse_monitor.py 55–58).

        func start() -> Bool {
            close()
            let mask = [CGEventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
                .reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) } // mouse_monitor.py 23–24.
            port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
                                     callback: { _, type, event, owner in
                                         if let owner { Unmanaged<MouseTap>.fromOpaque(owner).takeUnretainedValue().receive(type, event) }
                                         return Unmanaged.passUnretained(event) // Listen-only: even a disabled or error case never swallows input.
                                     }, userInfo: Unmanaged.passUnretained(self).toOpaque())
            guard let port else { return false } // Never prompt for permission or run a second observer.
            source = CFMachPortCreateRunLoopSource(nil, port, 0)
            guard let source else { close(); return false }
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            enable()
            guard enabled else { close(); return false } // A retained failed tap would bypass the retry backoff (mouse_monitor.py 35–37).
            return true
        }

        func enable() {
            guard let port, CFMachPortIsValid(port) else { return }
            CGEvent.tapEnable(tap: port, enable: true)
            health.restart(systemCount: Self.hardwareLeftPresses)
        }

        func clicksStalled() -> Bool { enabled && health.isStalled(systemCount: Self.hardwareLeftPresses) }

        func close() {
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            if let port { CFMachPortInvalidate(port) }
            port = nil
            source = nil
            health.forget()
        }

        private func receive(_ type: CGEventType, _ event: CGEvent) {
            guard port != nil else { return } // A callback already queued for a closed tap owns no click (mouse_monitor.py 42–43).
            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                onEvent(type, event) // Cancel work that may have missed input, then re-enable.
                enable()
            case .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown:
                if type == .leftMouseDown { health.receivedMouseDown() }
                onEvent(type, event)
            default:
                break
            }
        }

        private static var hardwareLeftPresses: UInt32 { CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown) } // Hardware state ignores app-targeted synthetic clicks (mouse_monitor.py 79–80).
    }
}
