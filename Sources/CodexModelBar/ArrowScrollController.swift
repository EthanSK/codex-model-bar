import AppKit
import os

/// Process-specific taps give us the actual key recipient, including a
/// nonactivating Agent Flow panel. Never bind Command-W/S themselves. — GPT-6.3 Astra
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

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    deinit { stop() }

    func update(_ snapshot: CodexWindowTracker.Snapshot, available: Bool, knownInput: AXUIElement?) {
        guard available, enabled, snapshot.shouldShowToolbar, let pid = snapshot.codexPID,
              let window = snapshot.taskWindows.first(where: { $0.id == snapshot.focusedWindowID && !$0.isMostlyCovered })
        else { stop(); return }
        let flow = NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID)
        let flowPID = flow.count == 1 ? flow[0].processIdentifier : nil
        let context = Context(pid: pid, flowPID: flowPID, window: window.id, bounds: window.bounds, knownInput: knownInput)
        if let session, session.refresh(context) { return }
        stop()
        session = Session(context)
    }

    private func stop() {
        session?.close()
        session = nil
    }

    /// Keep the keyboard off the app's main run loop and the model switcher's AX
    /// queue. Only a matching shortcut initiates an Accessibility read. — GPT-6.3 Astra
    private final class Session {
        private let current: OSAllocatedUnfairLock<Context?>
        private var taps = [Tap]()
        private let loop = OSAllocatedUnfairLock<CFRunLoop?>(initialState: nil)
        private var motion = ArrowScroll()
        private var target: ArrowScrollTarget?
        private var timer: Timer?
        private var checkedAt: TimeInterval = 0
        private var suppressed = Set<CGKeyCode>()

        init(_ context: Context) {
            current = OSAllocatedUnfairLock(initialState: context)
            taps = [context.pid, context.flowPID].compactMap { $0 }.compactMap { pid in
                Tap(pid: pid) { [weak self] type, event in
                    autoreleasepool { self?.handle(type, event, pid: pid) ?? false }
                }
            }
            Log.info("arrow-scroll listeners=\(taps.count) codex=\(taps.contains { $0.pid == context.pid }) flow=\(taps.contains { $0.pid == context.flowPID })")
            guard !taps.isEmpty else { return }
            Thread.detachNewThread { [self] in
                Thread.current.name = "Model Bar arrow scrolling"
                let worker = CFRunLoopGetCurrent()!
                loop.withLock { $0 = worker }
                defer { loop.withLock { $0 = nil }; cancel() }
                guard current.withLock({ $0 != nil }) else { return }
                for tap in taps { CFRunLoopAddSource(worker, tap.source, .defaultMode) }
                CFRunLoopRun()
            }
        }

        func refresh(_ context: Context) -> Bool {
            guard current.withLock({ $0?.pid == context.pid && $0?.flowPID == context.flowPID }),
                  taps.count == (context.flowPID == nil ? 1 : 2), taps.allSatisfy({ $0.valid }) else { return false }
            current.withLock { $0 = context }
            return true
        }

        func close() {
            current.withLock { $0 = nil }
            for tap in taps { CFMachPortInvalidate(tap.port) }
            if let worker = loop.withLock({ $0 }) {
                CFRunLoopStop(worker)
            }
        }

        private func handle(_ type: CGEventType, _ event: CGEvent, pid: pid_t) -> Bool {
            switch type {
            case .flagsChanged:
                if !ArrowScroll.matches(event.flags) { cancel() }
            case .keyUp:
                let key = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
                if motion.key == key { cancel() }
                return suppressed.remove(key) != nil
            case .keyDown:
                let key = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    if motion.key != key || !ArrowScroll.matches(event.flags) { cancel() }
                    return suppressed.contains(key)
                }
                cancel()
                suppressed.remove(key)
                guard ArrowScroll.matches(event.flags), ArrowScroll.direction(key) != nil,
                      let context = liveContext(), let selected = ArrowScrollTarget.resolve(context, recipient: pid),
                      let points = motion.begin(key: key, at: now), send(points, to: selected) else { return false }
                suppressed.insert(key)
                target = selected
                checkedAt = now
                let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in autoreleasepool { self?.advance() } }
                self.timer = timer
                RunLoop.current.add(timer, forMode: .default)
                Log.info("arrow-scroll started source=\(pid == context.pid ? "codex" : "flow") window=\(context.window)")
                return true
            default:
                cancel()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { suppressed.removeAll() }
            }
            return false
        }

        private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

        private func liveContext() -> Context? {
            guard let context = current.withLock({ $0 }), !AX.hasQueuedAction,
                  let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  front == context.pid || front == context.flowPID else { return nil }
            return context
        }

        private func advance() {
            guard let target, let context = liveContext(), context.window == target.window,
                  stillHeld() else { cancel(); return }
            if now - checkedAt >= 0.1 {
                guard let fresh = ArrowScrollTarget.resolve(context, recipient: target.recipient),
                      target.matches(fresh) else { cancel(); return }
                guard stillHeld() else { cancel(); return }
                checkedAt = now
            }
            if let points = motion.step(at: now), !send(points, to: target) { cancel() }
        }

        private func stillHeld() -> Bool {
            guard let key = motion.key else { return false }
            return ArrowScroll.canHold(arrowDown: CGEventSource.keyState(.hidSystemState, key: key),
                                       leftDown: CGEventSource.keyState(.hidSystemState, key: 55),
                                       flags: CGEventSource.flagsState(.hidSystemState))
        }

        private func send(_ points: Int32, to target: ArrowScrollTarget) -> Bool {
            guard let context = liveContext(), context.window == target.window, context.bounds == target.bounds,
                  let event = ArrowScroll.wheel(points, at: target.point, window: target.window, bounds: context.bounds) else { return false }
            event.postToPid(context.pid)
            return true
        }

        private func cancel() {
            timer?.invalidate()
            timer = nil
            motion = ArrowScroll()
            target = nil
        }
    }

    private final class Tap {
        let pid: pid_t
        let handle: (CGEventType, CGEvent) -> Bool
        private(set) var port: CFMachPort!
        private(set) var source: CFRunLoopSource!
        var valid: Bool { CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) }

        init?(pid: pid_t, handle: @escaping (CGEventType, CGEvent) -> Bool) {
            self.pid = pid
            self.handle = handle
            let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
                .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
            let ref = Unmanaged.passUnretained(self).toOpaque()
            guard let tap = CGEvent.tapCreateForPid(pid: pid, place: .tailAppendEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: { _, type, event, info in
                    if let info, Unmanaged<Tap>.fromOpaque(info).takeUnretainedValue().handle(type, event) { return nil }
                    return Unmanaged.passUnretained(event)
                }, userInfo: ref) else { return nil }
            port = tap
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            if source == nil { CFMachPortInvalidate(tap); return nil }
        }
    }
}
