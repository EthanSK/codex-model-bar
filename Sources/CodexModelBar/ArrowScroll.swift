import AppKit
import CodexModelBarCore

/// A tap and a hold start with exactly the same motion. No wheel event on key-down,
/// no burst to catch up after a slow frame. Found and fixed by GPT-6.3 Astra.
struct ArrowScroll {
    static let title = "Scroll the chat with left ⌘ + ↑ or ↓"
    static let preference = "scrollChatWithLeftCommand"
    static let tiersPreference = "speedUpRepeatedArrowHolds"
    static let leftCommand = CGEventFlags(rawValue: 0x8) // NX_DEVICELCMDKEYMASK
    static let tapDistance: Int32 = 20
    static let pointsPerSecond: Double = 200
    /// Only the held part speeds up. A quick tap always travels the same distance. — GPT-6.3 Astra
    struct Tier: Equatable {
        static let normal = Tier(multiplier: 1)
        let multiplier: Double
        private init(multiplier: Double) { self.multiplier = multiplier }
        var next: Self { Tier(multiplier: min(5, multiplier + 0.5)) }
    }

    private(set) var tier: Tier = .normal
    private(set) var key: CGKeyCode?
    private(set) var finishing = false
    private var last: TimeInterval = 0
    private var elapsed: TimeInterval = 0
    private var delivered: Int32 = 0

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

    mutating func begin(key: CGKeyCode, at now: TimeInterval, tier: Tier = .normal) {
        self = ArrowScroll()
        guard Self.direction(key) != nil else { return }
        self.key = key
        self.tier = tier
        last = now
    }

    mutating func release() {
        if delivered >= Self.tapDistance { key = nil }
        else { finishing = true }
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
        let tapTime = Double(Self.tapDistance) / Self.pointsPerSecond + ramp / 2
        let held = max(0, elapsed - tapTime)
        let extra = (tier.multiplier - 1) * travelTime(held, ramp: 0.12)
        let distance = Self.pointsPerSecond * (travelTime(elapsed, ramp: ramp) + extra)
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

    /// Stay inside this Conversation's right margin, away from the draft, sidebar,
    /// nested code blocks and adjacent chats. Coordinates are AX/Quartz points. — GPT-6.3 Astra
    static func anchor(window: CGRect, pane: CGRect, input: CGRect) -> CGPoint? {
        guard PaneClickFocus.isInside(pane, outer: window), pane.width >= 120,
              !input.isEmpty, pane.contains(CGPoint(x: input.midX, y: input.midY)),
              input.minY - pane.minY >= 100 else { return nil }
        return CGPoint(x: pane.maxX - 20, y: (pane.minY + input.minY) / 2)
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
