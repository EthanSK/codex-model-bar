import AppKit

/// Both hosts feed this from their existing keyboard tap. All state, including
/// the timer, lives on that tap's run loop. Sample the current position only
/// for a wheel frame. Never hook mouse movement, click or move the pointer.
public final class PointerArrowScroll {
    private var keys: ArrowScrollKeys
    private let speedSteps: Bool
    private let accelerates: Bool
    private let owner: () -> pid_t?
    private var pid: pid_t?
    private var presses: UInt32 = 0
    private var timer: Timer?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    public init(allowLeftVertical: Bool = false, speedSteps: Bool, accelerates: Bool,
                owner: @escaping () -> pid_t?) {
        keys = ArrowScrollKeys(bothCommands: !allowLeftVertical, horizontal: true)
        self.speedSteps = speedSteps
        self.accelerates = accelerates
        self.owner = owner
    }

    private var clicks: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .otherMouseDown)
    }

    public func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let consumed = keys.handle(type, event) {
            guard let next = owner() else { return nil }
            let count = clicks
            let same = speedSteps && pid == next && count == presses
            pid = next
            presses = count
            timer?.invalidate()
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                autoreleasepool { self?.advance() }
            }
            self.timer = timer
            RunLoop.current.add(timer, forMode: .default)
            return .init(time: now, continuesTarget: same, accelerates: accelerates)
        }
        if timer != nil && keys.motion.key == nil { stop() }
        return consumed
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        keys.motion = ArrowScroll()
        if !keys.canContinue { pid = nil }
    }

    private func advance() {
        guard let key = keys.motion.key, let pid, owner() == pid, clicks == presses else {
            self.pid = nil
            stop()
            return
        }
        if !keys.motion.finishing {
            let held = ArrowScroll.canHold(arrowDown: CGEventSource.keyState(.hidSystemState, key: key),
                                            leftDown: CGEventSource.keyState(.hidSystemState, key: 55),
                                            flags: CGEventSource.flagsState(.hidSystemState))
            if !held || (keys.needsBoth(key) && !CGEventSource.keyState(.hidSystemState, key: 54)) {
                keys.releaseMotion()
            }
        }
        if let points = keys.motion.step(at: now) {
            guard let point = CGEvent(source: nil)?.location,
                  let wheel = ArrowScroll.pointerWheel(points, key: key, at: point),
                  owner() == pid, clicks == presses else {
                self.pid = nil
                stop()
                return
            }
            wheel.post(tap: .cgSessionEventTap)
        }
        if keys.motion.key == nil { stop() }
    }
}
