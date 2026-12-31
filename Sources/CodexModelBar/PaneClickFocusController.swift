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
    /// Only the current gesture can use Agent Flow's text-free live selection receipt.
    /// Both apps convert the same native release timestamp to wall time. — GPT-6.3 Astra
    struct Capture {
        let pid: pid_t
        let selectedAt: TimeInterval
        var confirmed = false

        // Agent Flow publishes transitions, not a startup snapshot. If the bar
        // launched mid-session, only an exact live gesture receipt can end the
        // idle allowance early. Never infer a session or grant any later gesture.
        // Found and fixed by GPT-6.3 Astra.
        static func eligible(_ flow: PaneClickFocus.FlowActivity) -> Bool {
            flow.isActive || flow.epoch == 0
        }

        static func allowsEarlyFocus(active: Bool, epoch: UInt, confirmed: Bool, running: @autoclosure () -> Bool) -> Bool {
            confirmed && (active || (epoch == 0 && running()))
        }

        func matches(_ info: [AnyHashable: Any]?) -> Bool {
            guard info?["version"] as? Int == 1, info?["sourcePID"] as? Int == Int(pid),
                  let time = info?["selectedAt"] as? Double else { return false }
            return abs(time - selectedAt) < 0.002 // Allow clock sampling skew, never match by PID alone.
        }
    }

    /// A normal Stop or submit in the typing box is a new intent, never
    /// permission to replay the old selection timer. The sender owns no target.
    struct PrimaryFinish {
        static let name = "com.ethansk.agentflow.primaryFinishing.v1"
        let sent: TimeInterval
        let provider: pid_t
        private(set) var retryStarted: TimeInterval?
        var sampleStart: TimeInterval { retryStarted ?? sent }
        var deadline: TimeInterval { sampleStart + FocusRead.budget }
        let keys: UInt32
        let presses: UInt32
        let startRevision: UInt

        init?(_ note: Notification, providers: [pid_t], last: TimeInterval, now: TimeInterval, startRevision: UInt) {
            guard note.name.rawValue == Self.name, let info = note.userInfo,
                  info["version"] as? Int == 1, providers.count == 1,
                  info["providerPid"] as? Int == Int(providers[0]),
                  let sent = info["uptime"] as? Double, sent > last, sent <= now, now - sent < FocusRead.budget,
                  let k = info["keys"] as? Int, let keys = UInt32(exactly: k),
                  let p = info["presses"] as? Int, let presses = UInt32(exactly: p) else { return nil }
            self.sent = sent
            self.provider = providers[0]
            self.keys = keys
            self.presses = presses
            self.startRevision = startRevision
        }

        /// System-wide AX can return cannotComplete while the foreground app
        /// exposes its focused Conversation. A different owner always vetoes.
        /// Found and fixed by GPT-6.3 Astra.
        static func permitsOwner(_ owner: pid_t?, codex: pid_t, frontmost: Bool?) -> Bool {
            frontmost == true && (owner == nil || owner == codex)
        }

        func current(now: TimeInterval, presses: UInt32, flow: PaneClickFocus.FlowActivity) -> Bool {
            now >= sampleStart && now < deadline && self.presses == presses
                && startRevision == flow.startRevision && !flow.typing
        }

        /// A slow Conversation walk can use up the whole Stop check. Allow
        /// one more read, anchored to that same Stop, never a second write.
        /// A partial last AX call can fail just before the deadline.
        /// Found by GPT-6.3 Astra and Claude Opus 5.6. Fixed by GPT-6.3 Astra. — GPT-6.3 Astra
        func retryAfterTimeout(now: TimeInterval, incomplete: Bool) -> Self? {
            guard retryStarted == nil, now < deadline + FocusRead.budget,
                  now >= deadline || (incomplete && deadline - now <= FocusRead.attributeLimit) else { return nil }
            var retry = self
            retry.retryStarted = min(now, deadline)
            return retry
        }
    }

    private var lastFinish: TimeInterval = 0
    private static var pressCount: UInt32 {
        [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown].reduce(UInt32(0)) {
            $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)
        }
    }

    struct Request {
        let revision: UInt
        let keys: UInt32
        let pid: pid_t
        let point: CGPoint
        let clickCount: Int
        let dragPoints: CGFloat
        var flowStopRevision: UInt? // The old helper admits Flow state after its initial AX samples, not at mouse-up. Found and fixed by GPT-6.1 Sol.
        let pressedAt: TimeInterval
        var releasedAt: TimeInterval?
        var selection: PaneClickFocus.SelectionReturn = .initial
        var finish: PrimaryFinish?
        var retriedConversation: AXUIElement?
        var firstTextClick = false
        var appReturn = false // The old helper's app-return current() also vetoed a pending or held mouse press at every restore boundary, through the final write and verification (inspector.py 845–847); a press can begin before its monitor callback advances `revision`. Audit PF3. — Claude Opus 5.5
        var highlight: Bool { PaneClickFocus.isHighlight(clickCount: clickCount, dragPoints: dragPoints) }
        var shouldReturnFocus: Bool { !highlight || selection.delay != nil }

        static func pressTime(timestamp: TimeInterval, receivedAt: TimeInterval) -> TimeInterval {
            timestamp > 0 && timestamp <= receivedAt ? timestamp : receivedAt
        }

        /// Keep the first press on message text from moving the caret mid-selection. The time spent
        /// holding the mouse and reading the pane counts toward macOS's interval. Found and fixed by GPT-6.3 Astra. — GPT-6.3 Astra
        func admission(hit: PaneClickFocus.Path, now: TimeInterval, doubleClickInterval: TimeInterval,
                       stop: UInt, active: Bool, flowRunning: Bool = true) -> (request: Request, until: TimeInterval) {
            var admitted = self
            admitted.flowStopRevision = stop
            if clickCount == 1, !highlight, hit.nodes.first?.role == "AXStaticText" {
                admitted.firstTextClick = true
                return (admitted, max(now, pressedAt + doubleClickInterval))
            }
            let delay = PaneClickFocus.highlightDelay(clickCount: clickCount, dragPoints: dragPoints,
                                                      hasActiveFlow: active || !flowRunning, selection: selection)
            return (admitted, max(now, (releasedAt ?? now) + (delay ?? 0)))
        }

        /// A receipt can identify a live session missed at launch. It never skips “Ask in side chat”. — GPT-6.3 Astra
        func captureDeadline(until: TimeInterval, active: Bool, confirmed: Bool, epoch: UInt = 0, running: @autoclosure () -> Bool = false) -> TimeInterval {
            guard highlight, let releasedAt, let delay = selection.delay, Capture.allowsEarlyFocus(active: active, epoch: epoch, confirmed: confirmed, running: running()) else { return until }
            return min(until, releasedAt + delay)
        }

        /// A late Start still gets its capture allowance, overlapping the selection window. — GPT-6.3 Astra
        func deadlineAfterStart(now: TimeInterval) -> TimeInterval {
            max((releasedAt ?? now) + (selection.delay ?? 0), now + PaneClickFocus.captureOnStartDelay)
        }

        func interruption(revision current: UInt, keys count: UInt32, flow: PaneClickFocus.FlowActivity,
                          pressed: @autoclosure () -> Bool, flowTyping: Bool = false) -> String? {
            if !shouldReturnFocus { return "keep-selected" }
            if current != revision { return "newer-click-or-app-event" }
            if count != keys && !(highlight && flow.typing && flowTyping) { return "newer-key" }
            if !appReturn && !flow.permitsHighlight(capturedStopRevision: flowStopRevision) { return "flow-state-changed-after-admission" }
            if !appReturn && pressed() { return "newer-mouse-press" }
            if appReturn && pressed() { return "mouse-pressed-during-app-return" }
            return nil
        }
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
    private var revision: UInt = 0 {
        didSet { capture = nil; selectionCheck = nil; clearCountdown() }
    }
    private var capture: Capture?
    private var selectionCheck: FlowSelectionCheck?
    private var countdownRevision: UInt?
    var onHighlightWait: ((CGRect, TimeInterval) -> Void)?
    var onHighlightEnd: (() -> Void)?
    var onFocusChange: (() -> Void)?

    private func clearCountdown() {
        guard countdownRevision != nil else { return }
        countdownRevision = nil
        onHighlightEnd?()
    }
    private var lastCancelledRequest: UInt?
    private var mouseDown: (point: CGPoint, timestamp: TimeInterval)?
    private var flow = PaneClickFocus.FlowActivity()
    private var flowEpoch: UInt { flow.epoch }
    private var remembered: Target? // AX.queue owns this exact input reference; no text, rectangles learned from clicks, or disk history.
    private var writerLock: FileHandle? // The old helper's SingleInstance lock (helper_runtime.py 174–193), held for this process's life so a second Model Bar copy never becomes another Codex focus writer. macOS releases it on exit or crash. — Claude Opus 5.5
    private(set) var selectionReturn: PaneClickFocus.SelectionReturn = .initial
    private(set) var isEnabled = false // Ethan's existing on/off choice; off pauses only Codex reads, writes and the tap (inspector.py toggleFocus_ 1099–1103). — Claude Opus 5.5
    var ownsCodexFocus: Bool { writerLock != nil } // Only the owner may show or change the choice: a held copy writing it would consume the one-time import before ownership transfers.

    deinit { healthTimer?.invalidate() } // The run loop retains its timer; releasing a controller must stop its otherwise idle health callback too.

    func start() {
        precondition(Thread.isMainThread)
        guard workspaceObservers.isEmpty else { return }
        guard !Self.legacyHelperOwnsCodex() else {
            Log.info("pane-focus startup=held reason=legacy-helper-owns-codex")
            return // The old LaunchAgent is switched to --no-codex-focus before this app is restarted for the handover.
        }
        guard let lock = Self.writerLock() else {
            Log.info("pane-focus startup=held reason=writer-lock-held-or-unavailable")
            return // Like the old second instance, this copy stays out of Codex focus; it never quits or signals the owner.
        }
        writerLock = lock
        selectionReturn = Preferences.selectionReturn(in: .standard)
        isEnabled = Self.importedPreference(in: .standard) // Still imported only here, after both ownership checks.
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
        if isEnabled { arm(reason: "startup") }
        Log.info("pane-focus startup=\(isEnabled ? "enabled" : "off") owner=model-bar")
    }

    func stop() {
        precondition(Thread.isMainThread)
        disarm()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
        flowObservers.forEach(DistributedNotificationCenter.default().removeObserver)
        flowObservers.removeAll()
        isEnabled = false
        writerLock = nil // Closing the descriptor releases the lock, so a later start() can take it again.
    }

    /// The Settings and menu on/off control (inspector.py toggleFocus_ 1099–1103): saves the one existing choice and cancels in-flight click and app-return work. Off closes the tap and its health timer but keeps the Flow subscriptions, so Flow state is current when turned back on. — Claude Opus 5.5
    func setEnabled(_ enabled: Bool) {
        precondition(Thread.isMainThread)
        guard ownsCodexFocus, enabled != isEnabled else { return }
        isEnabled = enabled // Before the save: the save's defaults notification refreshes Settings, which reads this.
        UserDefaults.standard.set(enabled, forKey: Self.preferenceKey)
        if enabled { arm(reason: "turned-on") } else { disarm() }
        Log.info("pane-focus enabled=\(enabled)")
    }

    /// A preference change cancels old work. Never shorten a gesture already in progress. — GPT-6.3 Astra
    func setSelectionReturn(_ choice: PaneClickFocus.SelectionReturn) {
        precondition(Thread.isMainThread)
        guard ownsCodexFocus, choice != selectionReturn else { return }
        revision &+= 1
        selectionReturn = choice
        Preferences.saveSelectionReturn(choice, in: .standard)
    }

    private func arm(reason: String) {
        rearmMonitor(reason: reason)
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.healthTick() } // The old helper's 5 s health timer, in common modes (inspector.py 392–394).
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
    }

    /// Cancels captured click and app-return work and stops listening; the workspace and Flow observers stay. — Claude Opus 5.5
    private func disarm() {
        revision &+= 1
        mouseDown = nil
        healthTimer?.invalidate()
        healthTimer = nil
        mouseTap?.close()
        mouseTap = nil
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
            mouseDown = (point, Request.pressTime(timestamp: event.timestamp, receivedAt: ProcessInfo.processInfo.systemUptime))
            return
        }
        guard let down = mouseDown else { revision &+= 1; return }
        mouseDown = nil
        revision &+= 1
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == AppInfo.codexBundleID else { return } // As in the old helper, a press on Model Bar's own panel above Codex reaches the hit test below, whose owner check rejects it; a session tap has no documented own-process flag.
        let uptime = ProcessInfo.processInfo.systemUptime
        let request = Request(revision: revision, keys: Self.keyCount, pid: app.processIdentifier, point: point,
                              clickCount: event.clickCount, dragPoints: hypot(point.x - down.point.x, point.y - down.point.y),
                              flowStopRevision: nil, pressedAt: down.timestamp,
                              releasedAt: Request.pressTime(timestamp: event.timestamp, receivedAt: uptime),
                              selection: selectionReturn)
        // A click can change the native whole-chat border without moving the
        // caret. Refresh the display even for Keep selected and direct clicks.
        // Never pass a guessed destination. Found and fixed by GPT-6.3 Astra.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.revision == request.revision else { return }
            self.onFocusChange?()
        }
        guard request.shouldReturnFocus else { return }
        if request.highlight {
            // Keep distributed IPC off the mouse tap. A newer click cancels the query as well as the write.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == request.revision, self.isEnabled else { return }
                let apps = NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID)
                guard let app = apps.first else { return }
                guard apps.count == 1 else { self.revision &+= 1; return }
                let check = FlowSelectionCheck(pid: app.processIdentifier)
                self.selectionCheck = check
                Log.selection?.record("request=\(request.revision) release=\(request.releasedAt ?? 0) count=\(request.clickCount)")
                let note = check.request(at: Date())
                DistributedNotificationCenter.default().postNotificationName(note.name, object: check.id.uuidString,
                                                                              userInfo: note.userInfo, deliverImmediately: true)
            }
        }
        if request.highlight, Capture.eligible(flow), event.timestamp > 0, event.timestamp <= uptime {
            capture = Capture(pid: request.pid, selectedAt: Date().timeIntervalSince1970 + event.timestamp - uptime)
        }
        Log.info("pane-focus phase=click request=\(request.revision) highlight=\(request.highlight) click-count=\(request.clickCount)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.readClick(request, attempt: 0) } // Existing renderer settle, not a new delay.
    }

    private func isCurrent(_ request: Request) -> Bool {
        // Typing in Agent Flow during the selection countdown used to cancel the
        // side chat. Main only schedules work. Before every write on AX.queue,
        // check the real keyboard owner and reject keys from Codex or elsewhere.
        // Found and fixed by GPT-6.3 Astra.
        let scheduling = Thread.isMainThread
        let sampled = Self.keyCount
        let owner = !scheduling && request.highlight && sampled != request.keys ? AX.keyboardOwnerPID() : nil
        let check = {
            let reason: String?
            let count = Self.keyCount
            let flowTyping = self.selectionCheck?.allowsTyping(owner: owner, scheduling: scheduling,
                                                               stableRead: sampled == count) == true
            if !self.isEnabled { reason = "turned-off" }
            else if let finish = request.finish,
                    !finish.current(now: ProcessInfo.processInfo.systemUptime, presses: Self.pressCount, flow: self.flow) {
                reason = "finish-superseded"
            }
            else if let interrupted = request.interruption(revision: self.revision, keys: count, flow: self.flow,
                                                           pressed: self.mouseDown != nil || NSEvent.pressedMouseButtons != 0,
                                                           flowTyping: flowTyping) {
                reason = interrupted
            } else if NSWorkspace.shared.frontmostApplication?.processIdentifier != request.pid { reason = "foreground-changed" }
            else { reason = nil }
            if let reason, !request.appReturn, self.lastCancelledRequest != request.revision {
                self.lastCancelledRequest = request.revision
                Log.selection?.record("request=\(request.revision) cancel=\(reason) typing=\(self.flow.typing) owner=\(owner ?? 0)")
                Log.info("pane-focus phase=cancelled request=\(request.revision) reason=\(reason)")
            }
            return reason == nil
        }
        return Thread.isMainThread ? check() : DispatchQueue.main.sync(execute: check)
    }

    /// A missing first read leaves “the whole chat” outlined before the later
    /// focus check even runs. Spend one retry across both samples, keeping
    /// the original hit, deadline and gesture. Never retry a negative answer.
    /// Found by GPT-6.3 Astra and Claude Opus 5.6. Fixed by GPT-6.3 Astra. — GPT-6.3 Astra
    struct InitialRead {
        private(set) var retried = false

        mutating func sample<T>(started: TimeInterval, now: () -> TimeInterval,
                                retryIfCurrent: () -> Bool, read: () -> T?) -> T? {
            if let value = read() { return value }
            let deadline = started + FocusRead.budget
            guard !retried, now() < deadline, retryIfCurrent(), now() < deadline else { return nil }
            retried = true
            let value = read()
            return now() < deadline ? value : nil
        }
    }

    private func readClick(_ request: Request, attempt: Int) {
        guard isCurrent(request) else { return }
        guard AX.isTrusted else { traceSkip("accessibility-unavailable", request: request); return }
        let stop = flow.stopRevision
        AX.enqueueAction { [weak self] in
            guard let self, self.isCurrent(request) else { return }
            let app = self.application(request.pid)
            var initial = InitialRead()
            let uptime = { ProcessInfo.processInfo.systemUptime }
            func canRetry(_ stage: String) -> Bool {
                var pending = request
                pending.flowStopRevision = stop
                guard self.isCurrent(pending) else { return false }
                Log.info("pane-focus phase=initial-read-retry request=\(request.revision) stage=\(stage)")
                return true
            }
            let clickStarted = ProcessInfo.processInfo.systemUptime // Each sample's 0.75 s budget includes its own hit test or focus lookup (inspector.py 209–231).
            let hit = self.hitTest(request.point)
            let clicked = hit.flatMap { node in
                initial.sample(started: clickStarted, now: uptime, retryIfCurrent: { canRetry("hit-path") }) {
                    self.path(node, pid: request.pid, started: clickStarted, stopAtPane: true)
                }
            }
            if !initial.retried, attempt < 3 && (hit == nil || clicked?.proof.needsHitRetest == true) {
                // A native empty layer can retain an old frame, so window-size equality must not decide whether to re-read it. Keep the same three-retest limit and the old nil/window-sized settle; other neutral containers re-read without added padding. Pane proof below stays strict. Found by Claude Fable 5.2. Fixed by GPT-6.1 Sol.
                let delay = hit == nil || clicked?.proof.isCoarseHit == true ? 0.04 : 0
                Log.info("pane-focus phase=hit-retest request=\(request.revision) attempt=\(attempt + 1) delay-ms=\(Int(delay * 1000))")
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.readClick(request, attempt: attempt + 1) }
                return
            }
            guard let clicked else { self.traceSkip("initial-hit-unavailable", request: request); return }
            let focusStarted = uptime()
            var focused: AXUIElement?
            let sample = initial.sample(started: focusStarted, now: uptime, retryIfCurrent: { canRetry("focus") }) { () -> ReadPath? in
                if focused == nil { focused = self.read(app, kAXFocusedUIElementAttribute, until: focusStarted + FocusRead.budget) }
                guard let focused else { return nil }
                return self.path(focused, pid: request.pid, focusedIn: app, started: focusStarted, stopAtPane: true)
            }
            guard let focus = sample else { self.traceSkip("initial-focus-unavailable", request: request); return }
            guard focus.proof.isStable, CFEqual(clicked.window, focus.window) else { // The focus sample's own final recheck replaces the separate same-focus read here.
                self.traceSkip("initial-focus-unusable-or-window-changed", request: request); return
            }
            guard let plan = PaneClickFocus.plan(click: clicked.proof, focus: focus.proof, point: request.point, highlight: request.highlight) else {
                let hitRole = clicked.proof.nodes.first?.role ?? "unknown"
                let hasRegion = clicked.proof.nodes.contains(where: \.isConversation)
                self.traceSkip("unproven-chat-hit click-pane=\(clicked.proof.pane ?? "unknown") focus-pane=\(focus.proof.pane ?? "unknown") role=\(hitRole) conversation=\(hasRegion)", request: request); return
            }
            // Match the old helper's admission boundary after AX sampling. A mode Off before this point is baseline state, not cancellation of an already-admitted highlight. Found and fixed by GPT-6.1 Sol.
            let baseline = DispatchQueue.main.sync {
                let running = !request.highlight || self.flowRunning
                return (epoch: self.flowEpoch, stop: self.flow.stopRevision, active: (self.flow.isActive || self.selectionCheck?.recording == true) && running,
                        running: running, interval: NSEvent.doubleClickInterval)
            }
            let now = ProcessInfo.processInfo.systemUptime
            var checked = request
            if initial.retried {
                guard baseline.stop == stop, self.isCurrent(request),
                      Self.focusedConversation(focus.proof, plan: plan, window: CFHash(clicked.window)),
                      let index = clicked.proof.nodes.firstIndex(where: \.isConversation),
                      CFEqual(clicked.elements[index], focus.elements[0]) else {
                    self.traceSkip("initial-retry-target-changed-or-unproven", request: request); return
                }
                checked.retriedConversation = focus.elements[0]
            }
            let (admitted, until) = checked.admission(hit: clicked.proof, now: now, doubleClickInterval: baseline.interval,
                                                      stop: baseline.stop, active: baseline.active, flowRunning: baseline.running)
            let delayMS = Int(((until - now) * 1000).rounded())
            let editor = focus.proof.nodes.first?.isEditable.map { String($0) } ?? "unknown"
            Log.info("pane-focus phase=planned request=\(request.revision) from=\(focus.proof.pane ?? "unknown") pane=\(plan.pane) highlight=\(request.highlight) delay-ms=\(delayMS) first-text=\(admitted.firstTextClick) initial-editor=\(editor)")
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isCurrent(admitted) else { return }
                if admitted.highlight, self.flowEpoch == baseline.epoch,
                   until > ProcessInfo.processInfo.systemUptime {
                    self.countdownRevision = admitted.revision
                    let end = admitted.captureDeadline(until: until, active: baseline.active, confirmed: self.capture?.confirmed == true,
                                                       epoch: baseline.epoch, running: baseline.running)
                    self.onHighlightWait?(clicked.proof.windowFrame, end)
                }
                self.waitForHighlight(admitted, plan: plan, window: focus.window, epoch: baseline.epoch,
                                      idle: !baseline.active, until: until)
            }
        }
    }

    private func waitForHighlight(_ request: Request, plan: PaneClickFocus.Plan, window: AXUIElement,
                                  epoch: UInt, idle: Bool, until: TimeInterval) {
        guard isCurrent(request) else {
            if countdownRevision == request.revision { clearCountdown() }
            return
        }
        if request.highlight, flowEpoch != epoch {
            clearCountdown()
            guard idle, hasActiveFlow else {
                traceSkip("flow-epoch-changed-during-active-wait", request: request); return // A stop must not redirect Agent Flow's auto-send Return into a different input.
            }
            let now = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.asyncAfter(deadline: .now() + (request.deadlineAfterStart(now: now) - now)) { [weak self] in
                guard let self, self.hasActiveFlow, self.isCurrent(request) else { return }
                // Recording plus typing emits two starts; like the old helper, accept both while the same session remains active.
                self.beginFocus(request, plan: plan, window: window, epoch: self.flowEpoch)
            }
            return
        }
        let confirmed = capture?.confirmed == true || selectionCheck?.recording == true
        let deadline = request.captureDeadline(until: until, active: !idle, confirmed: confirmed, epoch: epoch, running: flowRunning)
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            let next = request.highlight ? min(0.025, remaining) : remaining
            DispatchQueue.main.asyncAfter(deadline: .now() + next) { [weak self] in
                self?.waitForHighlight(request, plan: plan, window: window, epoch: epoch, idle: idle, until: until)
            }
        } else {
            clearCountdown()
            capture = nil
            if deadline < until { Log.info("pane-focus phase=captured request=\(request.revision) click-count=\(request.clickCount)") }
            beginFocus(request, plan: plan, window: window, epoch: epoch)
        }
    }

    /// Ethan's “blue outline around the whole chat” means the Conversation can own
    /// focus independently of its editor. The old blinking-cursor repair deliberately
    /// focused the Conversation first. A cancelled second write could leave it there.
    /// Renew the caret in place instead. The pane itself is never a focus destination.
    /// Found and fixed by GPT-6.3 Astra. — GPT-6.3 Astra
    enum ClickAction {
        case placeCaret, focusInput, skip

        static func resolve(onInput: Bool, onConversation: Bool, unchanged: Bool, selection: Int?) -> Self {
            guard selection == 0 else { return .skip }
            if onInput { return .placeCaret }
            return unchanged || onConversation ? .focusInput : .skip
        }
    }

    /// On a transiently missing focus read, accept only the live focused landmark
    /// for this click. A generic group, outline or remembered pane proves nothing.
    /// Found and fixed by GPT-6.3 Astra. — GPT-6.3 Astra
    static func focusedConversation(_ path: PaneClickFocus.Path, plan: PaneClickFocus.Plan, window: UInt) -> Bool {
        guard path.isStable, path.pane == plan.pane, let leaf = path.nodes.first,
              leaf.isFocused == true, leaf.isEditable == false else { return false }
        return path.conversationIndex(matching: plan, window: window) == 0
    }

    /// The whole chat can stay focused when both immediate AX reads hit the
    /// same stall after the double-click wait. Space the reads out on the AX queue.
    /// A different window is a veto, never a reason to wait for it to change.
    /// Found by Claude Opus 5.6. Fixed by GPT-6.3 Astra. — GPT-6.3 Astra
    enum FocusRead: Equatable {
        case ready, retry, proveConversation, stop

        static let delay: TimeInterval = 0.04
        // A side-chat read returned after 233 ms. Use the existing AX sample
        // budget for all reads together, independent of the 200 ms write check.
        // Found and fixed by GPT-6.3 Astra.
        static let budget: TimeInterval = 0.75
        static let attributeLimit: TimeInterval = 0.04
        static let maximumRetries = 3

        static func resolve(sameWindow: Bool?, retryDeadline: TimeInterval?, now: TimeInterval,
                            missingFocus: Bool = false, attempt: Int = 0) -> Self {
            if sameWindow == false { return .stop }
            if let retryDeadline {
                guard now < retryDeadline else { return .stop }
                if missingFocus {
                    return attempt < maximumRetries && now + delay < retryDeadline ? .retry : .stop
                }
                return .proveConversation
            }
            return sameWindow == true ? .ready : .retry
        }
    }

    private func beginFocus(_ request: Request, plan: PaneClickFocus.Plan, window: AXUIElement, epoch: UInt,
                            retryDeadline: TimeInterval? = nil, attempt: Int = 0) {
        guard isCurrent(request) else { return }
        if request.highlight {
            Log.selection?.record("request=\(request.revision) pane=\(plan.pane) check=\(selectionCheck?.state.rawValue ?? "closed") focus-attempt=\(ProcessInfo.processInfo.systemUptime)")
        }
        if request.highlight, let check = selectionCheck, !check.state.permitsFocus {
            traceSkip("flow-" + check.state.rawValue, request: request)
            return
        }
        guard !request.highlight || epoch == flowEpoch else {
            traceSkip("flow-epoch-changed-before-focus", request: request); return
        }
        AX.enqueueAction { [weak self] in
            guard let self, self.isCurrent(request) else { return }
            let app = self.application(request.pid)
            let observed = self.focused(app)
            let owner: AXUIElement? = observed.flatMap { AX.attribute($0, kAXWindowAttribute) }
            let now = ProcessInfo.processInfo.systemUptime
            let action = FocusRead.resolve(sameWindow: owner.map { CFEqual($0, window) }, retryDeadline: retryDeadline,
                                           now: now, missingFocus: observed == nil, attempt: attempt)
            if action == .retry {
                guard self.isCurrent(request) else { return }
                let deadline = retryDeadline ?? now + FocusRead.budget
                Log.info("pane-focus phase=focus-read-retry request=\(request.revision) pane=\(plan.pane) attempt=\(attempt + 1)")
                // Re-enter only the focus check. Do not restart selection timing or re-hit-test the pointer.
                DispatchQueue.main.asyncAfter(deadline: .now() + FocusRead.delay) { [weak self] in
                    self?.beginFocus(request, plan: plan, window: window, epoch: epoch, retryDeadline: deadline, attempt: attempt + 1)
                }
                return
            }
            guard self.isCurrent(request) else { return }
            guard action != .stop, let initial = observed else {
                let reason = owner.map { !CFEqual($0, window) } == true ? "different-window" :
                    (observed == nil ? "missing-focus" : "expired-read")
                self.traceSkip("focus-or-window-unavailable-after-wait cause=" + reason, request: request); return
            }
            let conversation: AXUIElement
            if action == .proveConversation || request.retriedConversation != nil {
                let started = retryDeadline.map { $0 - FocusRead.budget } ?? now
                guard request.retriedConversation.map({ CFEqual($0, initial) }) != false,
                      let fresh = self.path(initial, pid: request.pid, focusedIn: app, started: started, stopAtPane: true),
                      CFEqual(fresh.window, window), self.isCurrent(request),
                      Self.focusedConversation(fresh.proof, plan: plan, window: CFHash(window)) else {
                    self.traceSkip("conversation-unproven-after-retry", request: request); return
                }
                // This exact focused leaf is already the measured region. No second walk or pointer fallback.
                conversation = initial
                Log.info("pane-focus phase=conversation-rechecked request=\(request.revision) pane=\(plan.pane)")
            } else {
                let role = AX.role(initial)
                if ["AXTextArea", "AXTextField", "AXComboBox"].contains(role) {
                    guard self.isComposer(initial), self.selectionLength(initial) == 0 else {
                        self.traceSkip("other-editor-or-draft-selection", request: request); return
                    }
                }
                // The Python writer re-found the measured Conversation after waiting. Keeping its earlier AX object could drop a highlight if Codex rebuilt that wrapper. Same window/pane/frame proof still applies. Found and fixed by GPT-6.1 Sol.
                guard let region = self.freshConversation(initial: initial, request: request, plan: plan, window: window) else {
                    self.traceSkip("measured-conversation-unavailable-after-wait", request: request); return
                }
                conversation = region
            }
            guard let input = self.findInput(conversation, frame: plan.frame)
                    ?? self.confirmPairedInput(in: conversation, plan: plan, window: window, request: request) else {
                self.traceSkip("pane-input-unavailable", request: request); return
            }
            guard self.sameWindow(input, window), self.sameWindow(conversation, window), self.isCurrent(request) else {
                self.traceSkip("window-or-focus-changed-during-lookup", request: request); return
            }
            let target = Target(input: input, conversation: conversation, frame: plan.frame, window: window, pid: request.pid, pane: plan.pane)
            // During intervening Flow typing, only finish the selection in the
            // still-focused Conversation. Never reset an already focused input
            // or retarget an old click over another editor. — GPT-6.3 Astra
            if request.retriedConversation != nil || (request.highlight && Self.keyCount != request.keys) {
                guard CFEqual(initial, conversation),
                      self.unselected(input),
                      self.isFocused(conversation, app: app) else {
                    self.traceSkip("target-changed-or-selected", request: request); return
                }
            }
            // The empty composer can lack a selected range while the pane holds focus.
            // Only a measured zero length can stand in for that missing range.
            // Found and fixed by GPT-6.3 Astra.
            let length = self.selectionLength(input) ?? ((AX.attribute(input, kAXNumberOfCharactersAttribute) as Int?) == 0 ? 0 : nil)
            guard let current = self.focused(app) ?? self.focused(app), self.isCurrent(request) else {
                self.traceSkip("focus-unavailable-at-write", request: request); return
            }
            let paneFocused = CFEqual(current, conversation)
            switch ClickAction.resolve(onInput: CFEqual(current, input), onConversation: paneFocused,
                                       unchanged: CFEqual(initial, current), selection: length) {
            case .placeCaret:
                self.finishFocus(target, request: request, source: "existing-input")
            case .focusInput:
                self.focusInput(target, request: request, from: current)
            case .skip:
                self.traceSkip(length == 0 ? "focus-changed-during-lookup" : "draft-selection-or-unreadable", request: request)
            }
        }
    }

    private func freshConversation(initial: AXUIElement, request: Request, plan: PaneClickFocus.Plan, window: AXUIElement) -> AXUIElement? {
        func matching(_ candidate: AXUIElement) -> AXUIElement? {
            guard let path = self.path(candidate, pid: request.pid, stopAtPane: true), CFEqual(path.window, window),
                  let index = path.proof.conversationIndex(matching: plan, window: CFHash(window)) else { return nil }
            return path.elements[index]
        }
        if let region = matching(initial) { return region }
        guard isCurrent(request) else { return nil }
        guard let hit = hitTest(request.point) else { return nil }
        return matching(hit)
    }

    private func traceSkip(_ reason: String, request: Request) {
        Log.info("pane-focus phase=skipped request=\(request.revision) reason=\(reason)")
    }

    private func focusInput(_ target: Target, request: Request, from current: AXUIElement) {
        let source = CFEqual(current, target.conversation) ? "conversation" : "click"
        guard sameWindow(target.input, target.window), isFocused(current, app: application(target.pid)),
              focusComposer(target, request: request) else {
            traceSkip("input-focus-not-applied", request: request)
            return
        }
        verify(target: target, request: request, allowRecovery: true) { [weak self] in
            self?.finishFocus(target, request: request, source: source)
        }
    }

    private func finishFocus(_ target: Target, request: Request, source: String) {
        let caret = placeCaret(target, request: request)
        guard caret != "superseded" else {
            traceSkip("focus-changed-before-caret", request: request); return
        }
        Log.info("pane-focus phase=focused request=\(request.revision) pane=\(target.pane) input=\(CFHash(target.input)) verified=true caret=\(caret) source=\(source)")
        laterRead(request, delay: 0.6) { [weak self] in self?.checkHeld(target, request: request) }
    }

    /// Share the existing 200 ms verification window. If the same pane still
    /// holds focus halfway through, spend the single recovery there instead of
    /// waiting for a successful write to schedule the hold check. No paste retry.
    /// Found by Claude Opus 5.6 and GPT-6.3 Astra. Fixed by GPT-6.3 Astra. — GPT-6.3 Astra
    static func shouldRecover(allowed: Bool, onConversation: Bool, remaining: TimeInterval) -> Bool {
        allowed && onConversation && remaining > 0 && remaining <= 0.1
    }

    /// Each verification read runs separately on the existing AX queue; selection waits and 600 ms hold checks never block other Model Bar controls. — GPT-6.3 Astra
    /// Chromium can expose the Conversation before its composer. Only the exact editor confirms success. Audit PF1. — Claude Opus 5.5, GPT-6.3 Astra
    private func verify(target: Target, request: Request, allowRecovery: Bool = false,
                        until: TimeInterval = ProcessInfo.processInfo.systemUptime + 0.2, success: @escaping () -> Void) {
        guard isCurrent(request) else { return }
        let actual = focused(application(target.pid))
        if let actual, CFEqual(actual, target.input), sameWindow(target.input, target.window) {
            // Codex can omit its focus notification. Ask for a fresh read,
            // including after Agent Flow, recovery and app return. No retry
            // of the focus write. Found and fixed by GPT-6.3 Astra.
            DispatchQueue.main.async { [weak self] in self?.onFocusChange?() }
            success(); return
        }
        let remaining = until - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else {
            Log.info("pane-focus phase=verify request=\(request.revision) pane=\(target.pane) verified=false")
            return
        }
        let onConversation = actual.map { CFEqual($0, target.conversation) } == true
        if Self.shouldRecover(allowed: allowRecovery, onConversation: onConversation, remaining: remaining) {
            recover(target, request: request, until: until)
            return
        }
        laterRead(request, delay: 0.025) { [weak self] in
            self?.verify(target: target, request: request, allowRecovery: allowRecovery && (actual == nil || onConversation),
                         until: until, success: success)
        }
    }

    private func checkHeld(_ target: Target, request: Request) {
        guard isCurrent(request), let actual = focused(application(target.pid)) else { return }
        if CFEqual(actual, target.input) {
            Log.info("pane-focus phase=held request=\(request.revision) pane=\(target.pane) verified=true")
            return
        }
        guard CFEqual(actual, target.conversation) else { return }
        recover(target, request: request)
    }

    private func recover(_ target: Target, request: Request, until: TimeInterval? = nil) {
        // A recovery verifies its own write without scheduling another hold check or retry.
        let measured = { self.isConversation(target.conversation) && self.frame(target.conversation) == target.frame } // pane_focuser.py is_region, checked before the lookup and again before the write (259, 265). Audit PF5.
        guard isCurrent(request), sameWindow(target.conversation, target.window),
              measured(), isComposer(target.input), let region = conversation(around: target.input, frame: target.frame),
              CFEqual(region, target.conversation), selectionLength(target.input) == 0, isCurrent(request),
              isFocused(target.conversation, app: application(target.pid)), sameWindow(target.input, target.window),
              measured(), until.map({ ProcessInfo.processInfo.systemUptime < $0 }) ?? true,
              focusComposer(target, request: request) else {
            traceSkip("recovery-no-longer-safe", request: request); return
        }
        verify(target: target, request: request, until: until ?? (ProcessInfo.processInfo.systemUptime + 0.2)) { [weak self] in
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
            if selectionCheck != nil { revision &+= 1 }
            flow.reset()
            return
        }
        if notification.name == NSWorkspace.didWakeNotification { Log.selection?.check() }
        guard isEnabled else { return } // Off pauses only Codex work: no rearm, departure memory or return. The Flow reset above stays current.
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
                              pressedAt: 0, appReturn: returning)
        AX.enqueueAction { [weak self] in
            guard let self else { return }
            if returning { self.restore(request) }
            else { self.remember(pid: pid) }
        }
    }

    /// pane_focuser.py remember 54–78: a usable, focus-stable departure sample whose leaf has real editable evidence, then a fresh same-input, same-window composer recheck. — Claude Opus 5.5
    private func remember(pid: pid_t) {
        remembered = nil
        let app = application(pid), started = ProcessInfo.processInfo.systemUptime
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != pid,
              let input: AXUIElement = read(app, kAXFocusedUIElementAttribute, until: started + FocusRead.budget),
              let path = path(input, pid: pid, focusedIn: app, started: started), path.proof.isStable,
              path.proof.nodes.first?.isEditable == true, let pane = path.proof.pane,
              let index = path.proof.nodes.firstIndex(where: \.isConversation), let frame = path.proof.nodes[index].frame else { return }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.1 // The original remember() recheck shares one 100 ms budget; separate 60 ms reads could outlive it. — GPT-6.1 Sol
        guard let current: AXUIElement = read(app, kAXFocusedUIElementAttribute, until: deadline), CFEqual(current, input),
              NSWorkspace.shared.frontmostApplication?.processIdentifier != pid,
              let window: AXUIElement = read(input, kAXWindowAttribute, until: deadline), CFEqual(window, path.window),
              read(input, kAXRoleAttribute, until: deadline) == kAXTextAreaRole as String,
              read(input, kAXDescriptionAttribute, until: deadline) == "Work with Codex" else { return }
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
        if focusComposer(target, request: request) {
            verify(target: target, request: request) {
                Log.info("pane-focus phase=restored pane=\(target.pane) verified=true") // No caret write on app return: preserve the draft's exact selection.
            }
        }
    }

    /// Keep the normal delay for “Ask in side chat”. When the selection is
    /// sealed, give the actual focused Conversation one immediate editor-only
    /// write. No retry, caret move, app activation, paste or simulated key.
    private func primaryFinishing(_ note: Notification) {
        let providers = NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID)
        guard let finish = PrimaryFinish(note, providers: providers.map(\.processIdentifier), last: lastFinish,
                                         now: ProcessInfo.processInfo.systemUptime, startRevision: flow.startRevision) else { return }
        lastFinish = finish.sent
        guard isEnabled, ownsCodexFocus, selectionReturn.delay != nil,
              let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == AppInfo.codexBundleID,
              finish.keys == Self.keyCount, finish.presses == Self.pressCount,
              mouseDown == nil, NSEvent.pressedMouseButtons == 0 else { return }
        revision &+= 1
        let request = Request(revision: revision, keys: finish.keys, pid: front.processIdentifier,
                              point: .zero, clickCount: 1, dragPoints: 0, flowStopRevision: nil,
                              pressedAt: finish.sent, finish: finish)
        Log.info("pane-focus phase=primary-finish request=\(request.revision)")
        readPrimaryFinish(request)
    }

    private func readPrimaryFinish(_ request: Request, expected: (region: AXUIElement, window: AXUIElement)? = nil) {
        AX.enqueueAction { [weak self] in
            guard let self, let finish = request.finish, self.isCurrent(request) else { return }
            let app = self.application(request.pid)
            guard self.finishOwner(app, pid: request.pid), let region = self.focused(app) else {
                self.traceSkip("finish-owner-or-focus-unavailable", request: request); return
            }
            if self.isComposer(region) {
                self.traceSkip("finish-already-in-input", request: request); return
            }
            guard self.isConversation(region) else {
                self.traceSkip("finish-not-conversation", request: request); return
            }
            if let expected {
                guard CFEqual(expected.region, region), self.sameWindow(region, expected.window),
                      NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID)
                        .map(\.processIdentifier) == [finish.provider] else {
                    self.traceSkip("finish-retry-target-changed", request: request); return
                }
            }
            let firstWindow: AXUIElement? = self.read(region, kAXWindowAttribute, until: finish.deadline)
            let observed = self.path(region, pid: request.pid, focusedIn: app, started: finish.sampleStart,
                                     stopAtPane: true, knownWindow: firstWindow)
            let plan = observed.flatMap { PaneClickFocus.finishPlan(focus: $0.proof) }
            func retryIfTimedOut() -> Bool {
                let now = ProcessInfo.processInfo.systemUptime
                guard let retry = finish.retryAfterTimeout(now: now, incomplete: plan == nil),
                      observed?.proof.isStable != false, observed?.proof.nodes.first?.isFocused != false,
                      let window = observed?.window ?? firstWindow else { return false }
                var pending = request
                pending.finish = retry
                guard self.isCurrent(pending), self.isFocused(region, app: app),
                      self.sameWindow(region, window) else {
                    self.traceSkip("finish-retry-cancelled", request: request); return true
                }
                Log.info("pane-focus phase=finish-read-retry request=\(request.revision) elapsed-ms=\(Int((now - finish.sent) * 1000))")
                self.readPrimaryFinish(pending, expected: (region, window))
                return true
            }
            if retryIfTimedOut() { return }
            guard let observed, let plan, expected.map({ CFEqual($0.window, observed.window) }) != false else {
                let elapsed = ProcessInfo.processInfo.systemUptime - finish.sent
                self.traceSkip("finish-unproven-conversation elapsed-ms=\(Int(elapsed * 1000))", request: request); return
            }
            guard self.isCurrent(request) else { return }
            let window = observed.window
            let candidate = self.confirmPairedInput(in: region, plan: plan, window: window, request: request)
                ?? self.findInput(region, frame: plan.frame, until: finish.deadline)
            if retryIfTimedOut() { return }
            guard let input = candidate, self.isCurrent(request), self.sameWindow(input, window),
                  let parent = self.conversation(around: input, frame: plan.frame), CFEqual(region, parent),
                  (AX.attribute(input, kAXEnabledAttribute) as Bool?) == true,
                  (AX.attribute(input, "AXHidden") as Bool?) != true,
                  self.unselected(input), self.sameWindow(region, window),
                  let active: AXUIElement = AX.attribute(app, kAXFocusedWindowAttribute), CFEqual(window, active),
                  self.finishOwner(app, pid: request.pid), self.isFocused(region, app: app),
                  AX.isFocused(region) else {
                self.traceSkip("finish-unproven-or-changed-input", request: request); return
            }
            let target = Target(input: input, conversation: region, frame: plan.frame, window: window,
                                pid: request.pid, pane: plan.pane)
            guard self.focusComposer(target, request: request) else { return }
            self.verify(target: target, request: request) {
                Log.info("pane-focus phase=focused request=\(request.revision) pane=\(plan.pane) verified=true source=primary-finish")
            }
        }
    }

    private func finishOwner(_ app: AXUIElement, pid: pid_t) -> Bool {
        PrimaryFinish.permitsOwner(AX.keyboardOwnerPID(), codex: pid,
                                   frontmost: AX.attribute(app, kAXFrontmostAttribute))
    }

    private func unselected(_ input: AXUIElement) -> Bool {
        if let length = selectionLength(input) { return length == 0 }
        return (AX.attribute(input, kAXNumberOfCharactersAttribute) as Int?) == 0
    }

    private func flowChanged(_ notification: Notification) {
        let name = notification.name.rawValue
        if notification.object as? String == "agent-flow-browser-playback" { return } // Same native broadcast tag as Agent Flow; playback ending must not release microphone capture protection.
        switch name {
        case FlowSelectionCheck.resultName, FlowSelectionCheck.pausedName:
            guard var check = selectionCheck else { return }
            check.receive(notification)
            guard check.state != selectionCheck?.state else { return }
            selectionCheck = check
            Log.selection?.record("request=\(revision) flow=\(check.state.rawValue)")
            if check.state == .paused || check.state == .stopping { revision &+= 1 }
            return
        case PrimaryFinish.name:
            primaryFinishing(notification)
            return
        case Self.capturedName:
            if Capture.eligible(flow), capture?.matches(notification.userInfo) == true { capture?.confirmed = true }
            return
        case "com.ethansk.voiceink.typingBoxKeyboardReturnOn": flow.receive(.typingStarted)
        case "com.ethansk.voiceink.typingBoxKeyboardReturnOff": flow.receive(.typingStopped)
        case "com.ethansk.voiceink.recordingStarted", "com.ethansk.voiceink.recordingCaptureStarted.v1": flow.receive(.recordingStarted)
        case "com.ethansk.voiceink.recordingStopped", "com.ethansk.voiceink.recordingCaptureStopped.v1",
             "com.ethansk.voiceink.recordingStoppedPreservingPlayback": flow.receive(.recordingStopped)
        default: return
        }
        if !flow.isActive { capture = nil }
        Log.info("pane-focus phase=flow-state recording=\(flow.recording) typing-return=\(flow.typing) epoch=\(flow.epoch) stop=\(flow.stopRevision)")
    }

    private var hasActiveFlow: Bool { flow.isActive && flowRunning }

    private var flowRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID).isEmpty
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

    /// The old helper's bounded ancestor sample (inspector.py AXReader.sample 208–300). Every read shares the 0.75 s budget. A cycle makes the path unusable. A spent budget, missing parent or the 48-node limit leaves a partial path, which stays usable because its window is known (pane_model.py usable_path 71–76). With `focusedIn` it is the focus sample: only its leaf gets editable evidence, and the app's focus is rechecked in the reserved last 100 ms. `freshConversation` deliberately ignores `isStable`, because the click already proved that Conversation. — Claude Opus 5.5, GPT-6.3 Astra
    private func path(_ element: AXUIElement, pid: pid_t, focusedIn app: AXUIElement? = nil,
                      started: TimeInterval = ProcessInfo.processInfo.systemUptime, stopAtPane: Bool = false,
                      knownWindow: AXUIElement? = nil) -> ReadPath? {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return nil }
        let deadline = started + FocusRead.budget
        var window: AXUIElement? = knownWindow ?? read(element, kAXWindowAttribute, until: deadline) // AXWindow first, as the old reader (inspector.py 244–249); a window hit has none, so the role check below is read only then.
            ?? (read(element, kAXRoleAttribute, until: deadline) == kAXWindowRole as String ? element : nil)
        var windowFrame = window.flatMap { frame($0, until: deadline) }
        var elements: [AXUIElement] = [], evidence: [PaneClickFocus.Node] = []
        var next: AXUIElement? = element, sawConversation = false, isStable = true
        for _ in 0..<48 {
            guard let node = next, ProcessInfo.processInfo.systemUptime < deadline else { break } // Partial evidence, not a failure (pane_model.py PARTIAL_READ_ERRORS).
            guard !elements.contains(where: { CFEqual($0, node) }) else { isStable = false; break } // "Ancestor cycle" is fatal, never partial evidence (inspector.py 255–258).
            guard let step = ancestryStep(node, until: deadline) else { return nil }
            let role = step.role, subrole = step.subrole
            let conversation = subrole == "AXLandmarkRegion" && read(node, kAXDescriptionAttribute, until: deadline) == "Conversation" // A description is read only for a landmark region (inspector.py 263–266).
            sawConversation = sawConversation || conversation
            let editable: Bool? = app != nil && elements.isEmpty ? self.editable(node, role: role, until: deadline) : nil // Only the focus leaf carries editable evidence (inspector.py 270–271); no plan reads any other node's.
            let classes: [String] = sawConversation && role == "AXGroup" ? read(node, "AXDOMClassList", until: deadline) ?? [] : []
            elements.append(node)
            evidence.append(PaneClickFocus.Node(role: role, subrole: subrole, identifier: sawConversation ? read(node, kAXIdentifierAttribute, until: deadline) ?? "" : "",
                                               domIdentifier: sawConversation ? read(node, "AXDOMIdentifier", until: deadline) ?? "" : "",
                                               frame: elements.count == 1 || conversation ? frame(node, until: deadline) : nil,
                                               isConversation: conversation, isMainContent: classes.contains("@container/app-shell-main-content"),
                                               isEditable: editable,
                                               isFocused: app != nil && elements.count == 1 ? read(node, kAXFocusedAttribute, until: deadline) : nil)) // The old reader needs the leaf's own focus proof before a coarse hit may borrow its Conversation. — GPT-6.1 Sol
            // Clicks and Stop use the first pane marker above the Conversation.
            // Leave the remaining time for verification. Found and fixed by GPT-6.3 Astra.
            if stopAtPane, windowFrame != nil, sawConversation, PaneClickFocus.Path.pane(in: evidence) != nil { break }
            if role == kAXWindowRole as String {
                if window == nil { window = node; windowFrame = frame(node, until: deadline) } // An unreadable leaf AXWindow may still be recovered from its actual window ancestor, as in the original reader. — GPT-6.1 Sol
                break
            }
            next = step.parent
        }
        if let app { // The focus recheck keeps its reserved 100 ms even after the walk spent its budget (inspector.py 209–213, 289–296).
            guard let check: AXUIElement = read(app, kAXFocusedUIElementAttribute, until: deadline + 0.1) else { return nil }
            isStable = isStable && CFEqual(check, element)
        }
        guard let window, let windowFrame else { return nil }
        return ReadPath(elements: elements, window: window,
                        proof: PaneClickFocus.Path(nodes: evidence, window: CFHash(window), windowFrame: windowFrame, isStable: isStable && !evidence.isEmpty))
    }

    /// One native round trip instead of three per ancestor keeps long chat
    /// clicks within their original deadline. Never step past an unreadable
    /// role, which might be a button. Found and fixed by GPT-6.3 Astra.
    private func ancestryStep(_ node: AXUIElement, until deadline: TimeInterval)
        -> (role: String, subrole: String, parent: AXUIElement?)? {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { return nil }
        AXUIElementSetMessagingTimeout(node, Float(min(FocusRead.attributeLimit, remaining)))
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXParentAttribute] as CFArray
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node, keys, [], &result) == .success,
              let fields = result as? [AnyObject], fields.count == 3,
              let role = fields[0] as? String, !role.isEmpty else { return nil }
        let parent = CFGetTypeID(fields[2]) == AXUIElementGetTypeID() ? (fields[2] as! AXUIElement) : nil
        return (role, fields[1] as? String ?? "", parent)
    }

    /// One budgeted attribute read, as AXReader.copy (inspector.py 120–133): min(40 ms, time left), and no read once the budget is spent. Each fresh reference gets its own limit, since the hit test no longer leaves a process-wide one behind. — Claude Opus 5.5
    private func read<T>(_ node: AXUIElement, _ name: String, until deadline: TimeInterval) -> T? {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { return nil }
        AXUIElementSetMessagingTimeout(node, Float(min(FocusRead.attributeLimit, remaining)))
        return AX.attribute(node, name)
    }

    /// AXReader.editable (inspector.py 144–158): a text role's own AXEditable, else settable selected text or value. Unreadable means unknown, never proof; no draft text is read. — Claude Opus 5.5
    private func editable(_ node: AXUIElement, role: String, until deadline: TimeInterval) -> Bool? {
        guard ["AXTextArea", "AXTextField", "AXComboBox"].contains(role) else { return false }
        if let declared: Bool = read(node, "AXEditable", until: deadline) { return declared }
        for name in [kAXSelectedTextAttribute, kAXValueAttribute] {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { break }
            AXUIElementSetMessagingTimeout(node, Float(min(FocusRead.attributeLimit, max(0.001, remaining))))
            var settable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(node, name as CFString, &settable) == .success, settable.boolValue { return true }
        }
        return nil
    }

    /// A large transcript can exhaust the downward walk before it reaches the
    /// text box. Prove the reverse path from the paired input in the same
    /// window. Never focus a prediction from the blue outline. — GPT-6.3 Astra
    private func confirmPairedInput(in region: AXUIElement, plan: PaneClickFocus.Plan,
                                    window: AXUIElement, request: Request) -> AXUIElement? {
        guard isCurrent(request), let cached = CodexUI.Cache.windowForLocated, CFEqual(cached, window),
              let input = CodexUI.Cache.located.composer, sameWindow(input, window), isComposer(input),
              let bounds = frame(input), PaneClickFocus.isInside(bounds, outer: plan.frame),
              (AX.attribute(input, kAXEnabledAttribute) as Bool?) == true,
              (AX.attribute(input, "AXHidden") as Bool?) != true, selectionLength(input) == 0,
              let fresh = path(input, pid: request.pid, started: request.finish?.sampleStart ?? ProcessInfo.processInfo.systemUptime,
                               stopAtPane: true),
              CFEqual(fresh.window, window),
              let index = Self.confirmedAncestor(in: fresh.proof, plan: plan, window: CFHash(window)),
              CFEqual(fresh.elements[index], region), isCurrent(request) else { return nil }
        Log.info("pane-focus phase=confirmed-parent request=\(request.revision) pane=\(plan.pane)")
        return input
    }

    static func confirmedAncestor(in path: PaneClickFocus.Path, plan: PaneClickFocus.Plan, window: UInt) -> Int? {
        guard path.isStable, path.pane == plan.pane,
              let index = path.conversationIndex(matching: plan, window: window),
              index == path.nodes.firstIndex(where: \.isConversation),
              !path.nodes[..<index].contains(where: { ["AXWebArea", "AXDialog", "AXSheet", ""].contains($0.role) })
        else { return nil }
        return index
    }

    private func findInput(_ region: AXUIElement, frame regionFrame: CGRect, until limit: TimeInterval = .infinity) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(region, 0.06)
        let deadline = min(limit, ProcessInfo.processInfo.systemUptime + 0.5)
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        var stack = AX.children(region).map { ($0, 1) }, count = 0
        while let (node, depth) = stack.popLast(), count < 400, ProcessInfo.processInfo.systemUptime < deadline {
            count += 1
            AXUIElementSetMessagingTimeout(node, 0.06)
            if isComposer(node), let bounds = frame(node), PaneClickFocus.isInside(bounds, outer: regionFrame) { return node }
            if depth < 10 { stack.append(contentsOf: AX.children(node).map { ($0, depth + 1) }) }
        }
        return nil
    }

    private func frame(_ node: AXUIElement, until deadline: TimeInterval? = nil) -> CGRect? {
        if deadline == nil { AXUIElementSetMessagingTimeout(node, 0.06) } // An app object's timeout does not apply to a newly copied window reference.
        func value(_ name: String) -> AXValue? {
            guard let deadline else { return AX.attribute(node, name) }
            return read(node, name, until: deadline) // A path's frame shares its budget, as AXReader.rect does (inspector.py 194–204).
        }
        guard let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute),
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
        CodexUI.isConversationRegion(node)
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
    /// All click, recovery and app-return writes are editor-only. Found and fixed by GPT-6.3 Astra. — GPT-6.3 Astra
    private func focusComposer(_ target: Target, request: Request) -> Bool {
        guard isComposer(target.input), isCurrent(request) else { return false }
        let error = AXUIElementSetAttributeValue(target.input, kAXFocusedAttribute as CFString, kCFBooleanTrue)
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
        guard exact(), isCurrent(request) else { return "superseded" } // Codex can move focus during the reads above; the old setter's final predicate re-read exact focus and window (325–329). Audit PF4.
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
        if let saved = defaults.object(forKey: preferenceKey) as? Bool { return saved }
        let enabled = legacyPreferenceAllowsFocus(home: home)
        defaults.set(enabled, forKey: preferenceKey)
        return enabled
    }

    /// One Codex focus writer per user, like the old helper's SingleInstance (helper_runtime.py 174–193): an exclusive, non-blocking flock in Model Bar's own Application Support folder. The OS releases it when the returned handle closes or the process exits; failing to get it never touches the owner. — Claude Opus 5.5
    static func writerLock(home: URL = FileManager.default.homeDirectoryForCurrentUser, filename: String = "pane-focus.lock") -> FileHandle? {
        let folder = home.appendingPathComponent("Library/Application Support/Codex Model Bar", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.appendingPathComponent(filename).path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { close(descriptor); return nil }
        fchmod(descriptor, 0o600) // As the old lock: owner-only even if an earlier file had wider permissions.
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true) // The file itself stays, like the old lock inode; only the lock ends.
    }

    private static let preferenceKey = "focusInputOnChatClick"

    private static var keyCount: UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }
    private static let capturedName = "com.ethansk.agentflow.selectionCaptured"
    private static let flowNames = [FlowSelectionCheck.resultName, FlowSelectionCheck.pausedName,
                                    PrimaryFinish.name, capturedName, "com.ethansk.voiceink.typingBoxKeyboardReturnOn", "com.ethansk.voiceink.typingBoxKeyboardReturnOff",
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
