import CoreGraphics
import Foundation

/// One keyboard stream, even when Agent Flow has a nonactivating editor over Codex.
/// Never copy or repost a key. Only an admitted arrow and its repeats/up are consumed.
/// Found and fixed by GPT-6.3 Astra.
public struct ArrowScrollKeys {
    public static let rightCommand = CGEventFlags(rawValue: 0x10) // NX_DEVICERCMDKEYMASK
    private let bothCommands: Bool
    private let horizontal: Bool

    public init(bothCommands: Bool = false, horizontal: Bool = false) {
        self.bothCommands = bothCommands
        self.horizontal = horizontal
    }

    // Left Command compatibility is vertical only. Never take over line navigation.
    private func needsBoth(_ key: CGKeyCode) -> Bool { bothCommands || ArrowScroll.isHorizontal(key) }

    private func matches(_ flags: CGEventFlags, key: CGKeyCode? = nil) -> Bool {
        ArrowScroll.matches(flags) && (!(key.map(needsBoth) ?? bothCommands) || flags.contains(Self.rightCommand))
    }

    // Ethan's remapped W/A/S/D holds report both Command flags even when macOS
    // reports key 54 up. Require a live Command key and use the flags for its sides.
    // With no side flags check each required key. Always check the live arrow.
    // Found and fixed by GPT-6.3 Astra.
    public func stillHeld(flags: CGEventFlags = CGEventSource.flagsState(.hidSystemState),
                          isDown: (CGKeyCode) -> Bool = { CGEventSource.keyState(.hidSystemState, key: $0) }) -> Bool {
        guard let key = motion.key, isDown(key) else { return false }
        if !flags.intersection([ArrowScroll.leftCommand, Self.rightCommand]).isEmpty {
            return matches(flags, key: key) && (isDown(55) || (flags.contains(Self.rightCommand) && isDown(54)))
        }
        return ArrowScroll.canHold(arrowDown: true, leftDown: isDown(55), flags: flags)
            && (!needsBoth(key) || isDown(54))
    }

    public static let mask = [CGEventType.keyDown, .keyUp, .flagsChanged]
        .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }

    public struct Start {
        let time: TimeInterval
        let continuesTarget: Bool
        let accelerates: Bool

        public init(time: TimeInterval, continuesTarget: Bool, accelerates: Bool = true) {
            self.time = time
            self.continuesTarget = continuesTarget
            self.accelerates = accelerates
        }
    }

    // Measure the gap after lifting the arrow, even after a long hold. Hardware
    // timestamps keep Accessibility latency and key repeat out of the rhythm. — GPT-6.3 Astra
    private struct Press {
        let key: CGKeyCode
        var tier: ArrowScroll.Tier
        var releasedAt: CGEventTimestamp?
    }
    private static let maxLiftNanoseconds: CGEventTimestamp = 450_000_000
    private var previous: Press?
    public var canContinue: Bool { previous != nil }
    private var claimed = Set<CGKeyCode>()
    public var motion = ArrowScroll()

    // A HID release can arrive before the key-up callback. Save the reached
    // speed on either path, but only actual key-up starts the lift interval.
    public mutating func releaseMotion() {
        if let key = motion.key, previous?.key == key { previous?.tier = motion.reachedTier }
        motion.release()
    }

    public mutating func handle(_ type: CGEventType, _ event: CGEvent, start: () -> Start?) -> Bool {
        switch type {
        case .flagsChanged:
            if !matches(event.flags, key: motion.key ?? previous?.key) {
                previous = nil
                if event.flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskHelp]).isEmpty {
                    motion.release()
                } else {
                    motion = ArrowScroll()
                }
            }
        case .keyDown, .keyUp:
            if type == .keyDown && !matches(event.flags) { previous = nil }
            // The ordinary typing path needs no key code, text, focus check or system call.
            guard !claimed.isEmpty || motion.key != nil || (type == .keyDown && matches(event.flags))
            else { return false }
            let key = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            if type == .keyUp {
                guard claimed.remove(key) != nil else { return false }
                if previous?.key == key { previous?.releasedAt = event.timestamp }
                if motion.key == key { releaseMotion() }
                return true
            }
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                if motion.key != key || !matches(event.flags, key: key) {
                    previous = nil
                    motion = ArrowScroll()
                }
                return claimed.contains(key)
            }
            motion = ArrowScroll()
            claimed.remove(key)
            guard ArrowScroll.direction(key) != nil, horizontal || !ArrowScroll.isHorizontal(key),
                  matches(event.flags, key: key),
                  let admitted = start() else { previous = nil; return false }
            var tier: ArrowScroll.Tier = .normal
            if admitted.continuesTarget, let previous, previous.key == key,
               let lift = previous.releasedAt, event.timestamp >= lift,
               event.timestamp - lift <= Self.maxLiftNanoseconds {
                tier = previous.tier.next
            }
            previous = Press(key: key, tier: tier)
            claimed.insert(key)
            motion.begin(key: key, at: admitted.time, tier: tier, accelerates: admitted.accelerates)
            return true
        default:
            previous = nil
            claimed.removeAll()
            motion = ArrowScroll()
        }
        return false
    }
}
