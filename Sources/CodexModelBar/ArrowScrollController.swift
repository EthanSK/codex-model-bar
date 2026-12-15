import AppKit
import os

/// A single session tap sees the original shortcut before macOS routes it to
/// overlapping Codex and Agent Flow windows. Found and fixed by GPT-6.3 Astra.
final class ArrowScrollController {
    typealias Context = ArrowScrollTarget.Context
    private var session: Session?
    private let defaults: UserDefaults
    var enabled: Bool {
        get { defaults.object(forKey: ArrowScroll.preference) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: ArrowScroll.preference)
            if !newValue { stop() }
        }
    }

    var tiersEnabled: Bool {
        get { defaults.object(forKey: ArrowScroll.tiersPreference) as? Bool ?? true }
        set { defaults.set(newValue, forKey: ArrowScroll.tiersPreference) }
    }

    var accelerates: Bool {
        get { defaults.object(forKey: ArrowScroll.accelerationPreference) as? Bool ?? true }
        set { defaults.set(newValue, forKey: ArrowScroll.accelerationPreference) }
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    deinit { stop() }

    func update(_ snapshot: CodexWindowTracker.Snapshot, available: Bool, visibleInput: ComposerOutline.VisibleInput) {
        guard available, enabled, snapshot.shouldShowToolbar, let pid = snapshot.codexPID,
              let window = snapshot.taskWindows.first(where: { $0.id == snapshot.focusedWindowID && !$0.isMostlyCovered })
        else { stop(); return }
        let flow = NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID)
        let flowPID = flow.count == 1 ? flow[0].processIdentifier : nil
        let context = Context(pid: pid, flowPID: flowPID, window: window.id, bounds: window.bounds, visibleInput: visibleInput)
        if let session, session.tiersEnabled == tiersEnabled, session.accelerates == accelerates, session.refresh(context) { return }
        stop()
        session = Session(context, tiersEnabled: tiersEnabled, accelerates: accelerates)
    }

    private func stop() {
        session?.close()
        session = nil
    }

    /// Keep the keyboard off the app's main run loop and the model switcher's AX
    /// queue. Only a matching shortcut initiates an Accessibility read. — GPT-6.3 Astra
    private final class Session {
        private let current: OSAllocatedUnfairLock<Context?>
        private var tap: Tap?
        private let loop = OSAllocatedUnfairLock<CFRunLoop?>(initialState: nil)
        let tiersEnabled: Bool
        let accelerates: Bool
        private var keys = ArrowScrollKeys()
        private let resolver = ArrowScrollTarget.Resolver()
        private var aim = ArrowScroll.Aim()
        private var hold = ArrowScrollTarget.Hold()
        private var target: ArrowScrollTarget?
        private var timer: Timer?
        private var checkedAt: TimeInterval = 0
        private var presses: UInt32 = 0
        private var firstWheelSince: TimeInterval?

        init(_ context: Context, tiersEnabled: Bool, accelerates: Bool) {
            self.accelerates = accelerates
            self.tiersEnabled = tiersEnabled
            current = OSAllocatedUnfairLock(initialState: context)
            tap = Tap { [weak self] type, event in
                autoreleasepool { self?.handle(type, event) ?? false }
            }
            Log.info("arrow-scroll listeners=\(tap == nil ? 0 : 1) keyboard-only=true")
            guard let tap else { return }
            Thread.detachNewThread { [self] in
                Thread.current.name = "Model Bar arrow scrolling"
                let worker = CFRunLoopGetCurrent()!
                loop.withLock { $0 = worker }
                defer { loop.withLock { $0 = nil }; cancel() }
                guard current.withLock({ $0 != nil }) else { return }
                CFRunLoopAddSource(worker, tap.source, .defaultMode)
                CFRunLoopRun()
            }
        }

        func refresh(_ context: Context) -> Bool {
            guard current.withLock({ $0?.pid == context.pid && $0?.flowPID == context.flowPID }),
                  tap?.valid == true else { return false }
            current.withLock { $0 = context }
            return true
        }

        func close() {
            current.withLock { $0 = nil }
            if let tap { CFMachPortInvalidate(tap.port) }
            if let worker = loop.withLock({ $0 }) {
                CFRunLoopStop(worker)
            }
        }

        // Observe only the change in click count. Agent Flow needs both edges of
        // a selection gesture untouched. Found and fixed by GPT-6.3 Astra.
        private var mousePresses: UInt32 {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
                &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
                &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .otherMouseDown)
        }

        private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
            let consumed = keys.handle(type, event) {
                let began = now
                let before = mousePresses
                guard let context = liveContext() else { Self.record("phase=press refused=context"); return nil }
                let outline = context.visibleInput.current
                let selected: ArrowScrollTarget
                switch resolver.resolve(context) {
                case .success(let value): selected = value
                case .failure(let miss):
                    Self.record("phase=press refused=\(miss.rawValue) outlined=\(context.visibleInput.current != nil) ms=\(Int((now - began) * 1000))")
                    return nil
                }
                guard let latest = liveContext(), latest.window == context.window, latest.bounds == context.bounds,
                      before == mousePresses else { Self.record("phase=press refused=context-changed"); return nil }
                let continues = tiersEnabled && presses == before && target?.matches(selected) == true
                presses = before
                target = selected
                aim = ArrowScroll.Aim()
                hold = ArrowScrollTarget.Hold(outline: outline)
                checkedAt = now
                firstWheelSince = began
                timer?.invalidate()
                let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in autoreleasepool { self?.advance() } }
                self.timer = timer
                RunLoop.current.add(timer, forMode: .default)
                return .init(time: checkedAt, continuesTarget: continues, accelerates: accelerates)
            }
            if consumed, type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
               let target, let context = current.withLock({ $0 }) {
                Self.record("started source=\(target.recipient == context.pid ? "codex" : "flow") window=\(target.window) speed=\(keys.motion.tier.multiplier)x")
            }
            if keys.motion.key == nil {
                if timer != nil { finishMotion() }
                if !keys.canContinue { target = nil }
            }
            // ArrowScrollKeys has now dropped any missed keys. Recover this tap
            // like the pane click listener without waiting for the trust poll.
            // Found by GPT-6.3 Astra and Claude Opus 5.5. Fixed by GPT-6.3 Astra.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput,
               current.withLock({ $0 != nil }), let port = tap?.port, CFMachPortIsValid(port) {
                CGEvent.tapEnable(tap: port, enable: true)
                Self.record("listener-reset timeout=\(type == .tapDisabledByTimeout) enabled=\(CGEvent.tapIsEnabled(tap: port))")
            }
            return consumed
        }

        private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

        // The shared diagnostic file can rotate on a key-down. Keep disk I/O
        // off the keyboard callback. Found and fixed by GPT-6.3 Astra.
        private static let logQueue = DispatchQueue(label: "ModelBar.ArrowScroll.log", qos: .utility)
        private static func record(_ message: String) {
            logQueue.async { Log.info("arrow-scroll \(message)") }
        }

        private func liveContext() -> Context? {
            guard let context = current.withLock({ $0 }), !AX.hasQueuedAction,
                  let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  front == context.pid || front == context.flowPID else { return nil }
            return context
        }

        private func advance() {
            guard var target, let context = liveContext(), context.window == target.window,
                  mousePresses == presses else { cancel(); return }
            if !keys.motion.finishing && !stillHeld() { keys.releaseMotion() }
            guard keys.motion.key != nil else { finishMotion(); return }
            let paused = hold.pausedAt != nil
            if paused && now - checkedAt < 0.04 { return }
            let revalidate = paused || now - checkedAt >= 0.1
            if revalidate {
                let result = resolver.resolve(context)
                guard presses == mousePresses else { cancel(); return }
                checkedAt = now
                let decision = hold.check(result, against: target, at: checkedAt,
                                          released: keys.motion.finishing || !stillHeld())
                guard case .resume = decision, case .success(let fresh) = result else {
                    let reason: String
                    if case .failure(let miss) = result { reason = miss.rawValue }
                    else { reason = paused ? "changed-or-expired" : "target-changed" }
                    if !paused || decision == .stop { Self.record("phase=hold \(decision)=\(reason)") }
                    if decision == .stop { cancel() }
                    return
                }
                // The draft can resize during a hold. Recheck the new points on
                // the same pane before sending. Found and fixed by GPT-6.3 Astra.
                if target.points != fresh.points {
                    aim = ArrowScroll.Aim()
                    target = fresh
                    self.target = fresh
                }
            }
            let check = aim.check(target.points, at: now, revalidate: revalidate) {
                target.hitsConversation($0, pid: context.pid)
            }
            switch check {
            case .pending: return
            case .blocked:
                Self.record("stopped reason=no-confirmed-transcript-point")
                cancel()
                return
            case let .verified(point):
                if let delta = keys.motion.step(at: now) {
                    guard send(delta, at: point, to: target) else { cancel(); return }
                    if let began = firstWheelSince {
                        Self.record("first-wheel-ms=\(Int((now - began) * 1000))")
                        firstWheelSince = nil
                    }
                }
            }
            if keys.motion.key == nil { finishMotion() }
        }

        private func stillHeld() -> Bool {
            guard let key = keys.motion.key else { return false }
            return ArrowScroll.canHold(arrowDown: CGEventSource.keyState(.hidSystemState, key: key),
                                       leftDown: CGEventSource.keyState(.hidSystemState, key: 55),
                                       flags: CGEventSource.flagsState(.hidSystemState))
        }

        private func send(_ points: Int32, at point: CGPoint, to target: ArrowScrollTarget) -> Bool {
            guard let context = liveContext(), context.window == target.window, context.bounds == target.bounds,
                  let event = ArrowScroll.wheel(points, at: point, window: target.window, bounds: context.bounds),
                  presses == mousePresses else { return false }
            guard hold.allows(context.visibleInput.current, for: target.input) else {
                Self.record("phase=hold stop=outline-changed")
                return false
            }
            event.postToPid(context.pid)
            return true
        }

        private func finishMotion() {
            firstWheelSince = nil
            timer?.invalidate()
            timer = nil
            keys.motion = ArrowScroll()
            // The next admitted press can compare identities, never reuse a stale destination.
            if !keys.canContinue { target = nil }
        }

        private func cancel() {
            target = nil
            finishMotion()
        }
    }

    private final class Tap {
        let handle: (CGEventType, CGEvent) -> Bool
        private(set) var port: CFMachPort!
        private(set) var source: CFRunLoopSource!
        var valid: Bool { CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) }

        init?(handle: @escaping (CGEventType, CGEvent) -> Bool) {
            self.handle = handle
            let ref = Unmanaged.passUnretained(self).toOpaque()
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
                eventsOfInterest: ArrowScrollKeys.mask, callback: { _, type, event, info in
                    if let info, Unmanaged<Tap>.fromOpaque(info).takeUnretainedValue().handle(type, event) { return nil }
                    return Unmanaged.passUnretained(event)
                }, userInfo: ref) else { return nil }
            port = tap
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            if source == nil { CFMachPortInvalidate(tap); return nil }
        }
    }
}
