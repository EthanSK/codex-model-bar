import AppKit
import CodexModelBarCore

/// A fresh tap and hold start with exactly the same motion. No wheel event on key-down,
/// no burst to catch up after a slow frame. Found and fixed by GPT-6.3 Astra.
struct ArrowScroll {
    static let title = "Scroll the chat with left ⌘ + ↑ or ↓"
    static let preference = "scrollChatWithLeftCommand"
    static let tiersPreference = "speedUpRepeatedArrowHolds"
    static let accelerationPreference = "accelerateHeldArrows"
    static let leftCommand = CGEventFlags(rawValue: 0x8) // NX_DEVICELCMDKEYMASK
    static let tapDistance: Int32 = 20
    // Keep the same gentle tap even when Ethan wants faster base scrolling. — GPT-6.3 Astra
    private static let tapSpeed: Double = 240
    static let pointsPerSecond: Double = 720
    /// Only held scrolling speeds up. Taps from rest keep their distance. — GPT-6.3 Astra
    struct Tier: Equatable {
        static let normal = Tier(multiplier: 1)
        let multiplier: Double
        private init(multiplier: Double) { self.multiplier = multiplier }
        // One full base speed per lift keeps the second and third holds distinct. — GPT-6.3 Astra
        static let ceiling: Double = 9
        var next: Self { raised(by: 1) }
        func raised(by amount: Double) -> Self { Tier(multiplier: min(Self.ceiling, multiplier + amount)) }
    }

    private(set) var tier: Tier = .normal
    private(set) var key: CGKeyCode?
    private(set) var finishing = false
    private var last: TimeInterval = 0
    private var elapsed: TimeInterval = 0
    private var accelerates = false
    // Leave time to read a line before speeding up. A short lift keeps the
    // speed already earned over a long hold. — GPT-6.3 Astra
    private var acceleratingTime: Double { accelerates ? max(0, elapsed - 0.75) : 0 }
    var reachedTier: Tier { tier.raised(by: acceleratingTime) }
    private var delivered: Int32 = 0
    private var resuming = false
    // A sequence of taps can earn a higher tier without ever having scrolled
    // beyond a tap. Only carry motion after a real hold. — GPT-6.3 Astra
    var wasScrolling: Bool { delivered > Self.tapDistance || (resuming && delivered > 0) }

    static func matches(_ flags: CGEventFlags) -> Bool {
        flags.contains([.maskCommand, leftCommand])
            && flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskHelp]).isEmpty
    }

    static func canHold(arrowDown: Bool, leftDown: Bool, flags: CGEventFlags) -> Bool {
        // HID state may omit device-specific flags. Key 55 proves the left side.
        arrowDown && leftDown && matches(flags.union(leftCommand))
    }

    static func direction(_ key: CGKeyCode) -> Int32? {
        switch key {
        case 126: return 1
        case 125: return -1
        default: return nil
        }
    }

    mutating func begin(key: CGKeyCode, at now: TimeInterval, tier: Tier = .normal,
                        accelerates: Bool = true, resuming: Bool = false) {
        self = ArrowScroll()
        guard Self.direction(key) != nil else { return }
        self.key = key
        self.tier = tier
        self.accelerates = accelerates
        self.resuming = resuming
        last = now
    }

    mutating func release() {
        if delivered >= Self.tapDistance || wasScrolling { key = nil }
        else {
            resuming = false // Released before the first resumed frame. Keep the small tap.
            finishing = true
        }
    }

    mutating func step(at now: TimeInterval) -> Int32? {
        guard let key, let sign = Self.direction(key), now > last else { return nil }
        elapsed += min(now - last, 1.0 / 30)
        last = now
        // Integrate a short acceleration ramp so the speed is independent of refresh rate.
        func travelTime(_ duration: TimeInterval, ramp: TimeInterval) -> Double {
            let time = min(duration, ramp)
            return time * time / (2 * ramp) + duration - time
        }
        let ramp = 0.06
        let tapTime = Double(Self.tapDistance) / Self.tapSpeed + ramp / 2
        let held = max(0, elapsed - tapTime)
        let extraSpeed = Self.pointsPerSecond * tier.multiplier - Self.tapSpeed
        // Add one base speed per second until the shared ceiling, then coast.
        // Integrate over the clamped frame clock so a stall never causes a jump.
        let accelerating = min(acceleratingTime, Tier.ceiling - tier.multiplier)
        let gain = accelerating * (acceleratingTime - accelerating / 2)
        // Ethan's brief lift resumes at the new scroll speed on the first frame.
        // Only ease in from rest. The time spent lifted never adds distance. — GPT-6.3 Astra
        let base = resuming ? Self.pointsPerSecond * tier.multiplier * elapsed
            : Self.tapSpeed * travelTime(elapsed, ramp: ramp) + extraSpeed * travelTime(held, ramp: 0.12)
        let distance = base + Self.pointsPerSecond * gain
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

    /// A wheel event carries its own destination and no keyboard modifiers.
    /// The pointer, insertion point and Agent Flow's keyboard stay put. — GPT-6.3 Astra
    static func wheel(_ points: Int32, at point: CGPoint, window: CGWindowID, bounds: CGRect) -> CGEvent? {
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
