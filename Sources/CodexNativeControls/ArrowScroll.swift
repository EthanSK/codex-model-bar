import AppKit

/// A fresh tap and hold start with exactly the same motion. No wheel event on key-down,
/// no burst to catch up after a slow frame. Found and fixed by GPT-6.3 Astra.
public struct ArrowScroll {
    public init() {}
    public static let leftCommand = CGEventFlags(rawValue: 0x8) // NX_DEVICELCMDKEYMASK
    public static let tapDistance: Int32 = 20
    // Keep the same gentle tap even when Ethan wants faster base scrolling. — GPT-6.3 Astra
    private static let tapSpeed: Double = 240
    // “Base scroll speed” is the steady 1× hold on either axis, before speed boosts.
    public static let pointsPerSecond: Double = 1_440
    /// A re-press selects a fixed speed. The first press starts at 1×. — GPT-6.3 Astra
    public struct Tier: Equatable {
        public static let normal = Tier(multiplier: 1)
        public let multiplier: Double
        private init(multiplier: Double) { self.multiplier = multiplier }
        public static let ceiling: Double = 9
        // Ethan wants a faster double-press. Start at 2.5× or one step above
        // the speed already reached, whichever is faster. — GPT-6.3 Astra
        public var next: Self { raised(by: max(1, 2.5 - multiplier)) }
        public func raised(by amount: Double) -> Self { Tier(multiplier: min(Self.ceiling, multiplier + amount)) }
    }

    public private(set) var tier: Tier = .normal
    public private(set) var key: CGKeyCode?
    public private(set) var finishing = false
    private var last: TimeInterval = 0
    private var elapsed: TimeInterval = 0
    private var accelerates = false
    // Leave time to read a line before speeding up. A short lift keeps the
    // speed already earned over a long hold. — GPT-6.3 Astra
    private var acceleratingTime: Double { accelerates ? max(0, elapsed - 0.75) : 0 }
    public var reachedTier: Tier { tier.raised(by: acceleratingTime) }
    private var delivered: Int32 = 0

    public static func matches(_ flags: CGEventFlags) -> Bool {
        flags.contains([.maskCommand, leftCommand])
            && flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskHelp]).isEmpty
    }

    public static func canHold(arrowDown: Bool, leftDown: Bool, flags: CGEventFlags) -> Bool {
        // HID state may omit device-specific flags. Key 55 proves the left side.
        arrowDown && leftDown && matches(flags.union(leftCommand))
    }

    public static func isHorizontal(_ key: CGKeyCode) -> Bool { key == 123 || key == 124 }

    public static func direction(_ key: CGKeyCode) -> Int32? {
        switch key {
        case 123, 126: return 1
        case 124, 125: return -1
        default: return nil
        }
    }

    // Ethan wants the area under the mouse, including Codex's side browser.
    // Let macOS hit-test an ordinary pixel wheel. No click, focus change,
    // Command modifier, horizontal swipe or browser history phase.
    public static func pointerWheel(_ points: Int32, key: CGKeyCode, at point: CGPoint) -> CGEvent? {
        guard points != 0, direction(key) != nil, point.x.isFinite, point.y.isFinite,
              let source = CGEventSource(stateID: .privateState) else { return nil }
        let horizontal = isHorizontal(key)
        guard let wheel = CGEvent(scrollWheelEvent2Source: source, units: .pixel,
                                  wheelCount: horizontal ? 2 : 1, wheel1: horizontal ? 0 : points,
                                  wheel2: horizontal ? points : 0, wheel3: 0) else { return nil }
        wheel.flags = []
        wheel.location = point
        return wheel
    }

    public mutating func begin(key: CGKeyCode, at now: TimeInterval, tier: Tier = .normal, accelerates: Bool = true) {
        self = ArrowScroll()
        guard Self.direction(key) != nil else { return }
        self.key = key
        self.tier = tier
        self.accelerates = accelerates && tier == .normal
        last = now
    }

    public mutating func release() {
        if delivered >= Self.tapDistance || (tier != .normal && delivered > 0) { key = nil }
        else { finishing = true }
    }

    // Ethan wants acceleration on the first press only. Even a re-press
    // during the first tap selects a steady speed immediately. A key already
    // released before its first frame still finishes as a small tap. — GPT-6.3 Astra
    private var distance: Double {
        if tier != .normal && !finishing { return Self.pointsPerSecond * tier.multiplier * elapsed }
        // Integrate a short acceleration ramp so the speed is independent of refresh rate.
        func travelTime(_ duration: TimeInterval, ramp: TimeInterval) -> Double {
            let time = min(duration, ramp)
            return time * time / (2 * ramp) + duration - time
        }
        let ramp = 0.06
        let tapTime = Double(Self.tapDistance) / Self.tapSpeed + ramp / 2
        let held = max(0, elapsed - tapTime)
        let extraSpeed = Self.pointsPerSecond - Self.tapSpeed
        // Add one base speed per second until the shared ceiling, then coast.
        // Integrate over the clamped frame clock so a stall never causes a jump.
        let accelerating = min(acceleratingTime, Tier.ceiling - tier.multiplier)
        let gain = accelerating * (acceleratingTime - accelerating / 2)
        return Self.tapSpeed * travelTime(elapsed, ramp: ramp)
            + extraSpeed * travelTime(held, ramp: 0.12)
            + Self.pointsPerSecond * gain
    }

    // A pause for a fresh target is not time spent accelerating. Resume with
    // one normal frame, without a catch-up jump. — GPT-6.3 Astra
    public mutating func step(at now: TimeInterval, resuming: Bool = false) -> Int32? {
        guard let key, let sign = Self.direction(key), now > last else { return nil }
        elapsed += min(now - last, resuming ? 1.0 / 60 : 1.0 / 30)
        last = now
        var next = Int32(distance.rounded())
        if finishing {
            // Ease the final few points of a tap. Releasing a sustained hold stops immediately.
            next = min(next, delivered + max(1, (Self.tapDistance - delivered + 1) / 2))
            if next >= Self.tapDistance { self.key = nil }
        }
        let points = next - delivered
        delivered = next
        return points == 0 ? nil : sign * points
    }

    /// A wheel event carries its own destination and no keyboard modifiers.
    /// The pointer, insertion point and Agent Flow's keyboard stay put. — GPT-6.3 Astra
    public static func wheel(_ points: Int32, at point: CGPoint, window: CGWindowID, bounds: CGRect) -> CGEvent? {
        // For a foreign window AppKit has no NSWindow to convert from. Supply the
        // window-relative Quartz point in Cocoa's bottom-up coordinate space.
        let localPoint = CGPoint(x: point.x - bounds.minX,
                                 y: CGDisplayBounds(CGMainDisplayID()).height - (point.y - bounds.minY))
        guard bounds.contains(point), window != 0, points != 0, let source = CGEventSource(stateID: .privateState),
              let delta = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1,
                                  wheel1: points, wheel2: 0, wheel3: 0),
              let event = NSEvent.mouseEvent(with: .mouseMoved, location: localPoint, modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(window),
                                   context: nil, eventNumber: 0, clickCount: 0, pressure: 0)?.cgEvent else { return nil }
        // NSEvent supplies the window and local position. Quartz supplies the
        // precise wheel type and deltas. Only the finished wheel is ever posted.
        event.type = .scrollWheel
        event.flags = []
        for field in [CGEventField.scrollWheelEventIsContinuous, .scrollWheelEventDeltaAxis1,
                      .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1] {
            event.setIntegerValueField(field, value: delta.getIntegerValueField(field))
        }
        return event
    }
}
