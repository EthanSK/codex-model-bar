import CoreGraphics
import Foundation

/// One keyboard stream, even when Agent Flow has a nonactivating editor over Codex.
/// Never copy or repost a key. Only an admitted arrow and its repeats/up are consumed.
/// Found and fixed by GPT-6.3 Astra.
struct ArrowScrollKeys {
    static let mask = [CGEventType.keyDown, .keyUp, .flagsChanged]
        .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }

    struct Start {
        let time: TimeInterval
        let continuesTarget: Bool
        var accelerates: Bool = true
    }

    // Measure the gap after lifting the arrow, even after a long hold. Hardware
    // timestamps keep Accessibility latency and key repeat out of the rhythm. — GPT-6.3 Astra
    private struct Press {
        let key: CGKeyCode
        var tier: ArrowScroll.Tier
        var wasScrolling = false
        var releasedAt: CGEventTimestamp?
    }
    private static let maxLiftNanoseconds: CGEventTimestamp = 450_000_000
    private var previous: Press?
    var canContinue: Bool { previous != nil }
    private var claimed = Set<CGKeyCode>()
    var motion = ArrowScroll()

    // A HID release can arrive before the key-up callback. Save the reached
    // speed on either path, but only actual key-up starts the lift interval.
    mutating func releaseMotion() {
        if let key = motion.key, previous?.key == key {
            previous?.tier = motion.reachedTier
            previous?.wasScrolling = motion.wasScrolling
        }
        motion.release()
    }

    mutating func handle(_ type: CGEventType, _ event: CGEvent, start: () -> Start?) -> Bool {
        switch type {
        case .flagsChanged:
            if !ArrowScroll.matches(event.flags) {
                previous = nil
                if event.flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskHelp]).isEmpty {
                    motion.release()
                } else {
                    motion = ArrowScroll()
                }
            }
        case .keyDown, .keyUp:
            if type == .keyDown && !ArrowScroll.matches(event.flags) { previous = nil }
            // The ordinary typing path needs no key code, text, focus check or system call.
            guard !claimed.isEmpty || motion.key != nil || (type == .keyDown && ArrowScroll.matches(event.flags))
            else { return false }
            let key = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            if type == .keyUp {
                guard claimed.remove(key) != nil else { return false }
                if previous?.key == key { previous?.releasedAt = event.timestamp }
                if motion.key == key { releaseMotion() }
                return true
            }
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                if motion.key != key || !ArrowScroll.matches(event.flags) {
                    previous = nil
                    motion = ArrowScroll()
                }
                return claimed.contains(key)
            }
            motion = ArrowScroll()
            claimed.remove(key)
            guard ArrowScroll.direction(key) != nil, ArrowScroll.matches(event.flags),
                  let admitted = start() else { previous = nil; return false }
            var tier: ArrowScroll.Tier = .normal
            var resuming = false
            if admitted.continuesTarget, let previous, previous.key == key,
               let lift = previous.releasedAt, event.timestamp >= lift,
               event.timestamp - lift <= Self.maxLiftNanoseconds {
                tier = previous.tier.next
                resuming = previous.wasScrolling
            }
            previous = Press(key: key, tier: tier)
            claimed.insert(key)
            motion.begin(key: key, at: admitted.time, tier: tier,
                         accelerates: admitted.accelerates, resuming: resuming)
            return true
        default:
            previous = nil
            claimed.removeAll()
            motion = ArrowScroll()
        }
        return false
    }
}
