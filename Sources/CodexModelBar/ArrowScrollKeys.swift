import CoreGraphics
import Foundation

/// One keyboard stream, even when Agent Flow has a nonactivating editor over Codex.
/// Never copy or repost a key. Only an admitted arrow and its repeats/up are consumed.
/// Found and fixed by GPT-6.3 Astra.
struct ArrowScrollKeys {
    static let mask = [CGEventType.keyDown, .keyUp, .flagsChanged]
        .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    private var claimed = Set<CGKeyCode>()
    var motion = ArrowScroll()

    mutating func handle(_ type: CGEventType, _ event: CGEvent, start: () -> TimeInterval?) -> Bool {
        switch type {
        case .flagsChanged:
            if !ArrowScroll.matches(event.flags) {
                if event.flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskHelp]).isEmpty {
                    motion.release()
                } else {
                    motion = ArrowScroll()
                }
            }
        case .keyDown, .keyUp:
            // The ordinary typing path needs no key code, text, focus check or system call.
            guard !claimed.isEmpty || motion.key != nil || (type == .keyDown && ArrowScroll.matches(event.flags))
            else { return false }
            let key = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            if type == .keyUp {
                if motion.key == key { motion.release() }
                return claimed.remove(key) != nil
            }
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                if motion.key != key || !ArrowScroll.matches(event.flags) { motion = ArrowScroll() }
                return claimed.contains(key)
            }
            motion = ArrowScroll()
            claimed.remove(key)
            guard ArrowScroll.direction(key) != nil, ArrowScroll.matches(event.flags),
                  let time = start() else { return false }
            claimed.insert(key)
            motion.begin(key: key, at: time)
            return true
        default:
            claimed.removeAll()
            motion = ArrowScroll()
        }
        return false
    }
}
