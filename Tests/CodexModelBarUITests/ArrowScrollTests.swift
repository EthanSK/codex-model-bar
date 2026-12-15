import AppKit
import XCTest
@testable import CodexModelBar

final class ArrowScrollTests: XCTestCase {
    private let left: CGEventFlags = [.maskCommand, .init(rawValue: 0x08)]
    private let right: CGEventFlags = [.maskCommand, .init(rawValue: 0x10)]
    private let window = CGRect(x: -1600, y: -400, width: 1500, height: 1000)

    func testLeftCommandOnlyAndKarabinerOptionalModifiers() {
        XCTAssertTrue(ArrowScroll.matches(left))
        XCTAssertTrue(ArrowScroll.matches(left.union([.maskNumericPad, .maskSecondaryFn, .maskAlphaShift])))
        XCTAssertTrue(ArrowScroll.matches(left.union(right)))
        for flags: CGEventFlags in [[], .maskCommand, right, left.union(.maskControl),
                                    left.union(.maskAlternate), left.union(.maskShift)] {
            XCTAssertFalse(ArrowScroll.matches(flags))
        }
        XCTAssertEqual(ArrowScroll.direction(126), 1)
        XCTAssertEqual(ArrowScroll.direction(125), -1)
        for key: CGKeyCode in [1, 13, 123, 124, 36, 53] { XCTAssertNil(ArrowScroll.direction(key)) }
    }

    func testHoldEndsEvenIfKeyUpWasDeliveredToADifferentApp() {
        XCTAssertTrue(ArrowScroll.canHold(arrowDown: true, leftDown: true, flags: .maskCommand))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: false, leftDown: true, flags: left))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: true, leftDown: false, flags: right))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: true, leftDown: true, flags: left.union(.maskShift)))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: true, leftDown: true, flags: []))
    }

    func testSessionCannotRedirectToAnotherPaneWindowOrKeyboardOwner() {
        let a = AXUIElementCreateApplication(1), b = AXUIElementCreateApplication(2)
        func target(_ input: AXUIElement, _ region: AXUIElement, _ recipient: pid_t, _ id: CGWindowID) -> ArrowScrollTarget {
            ArrowScrollTarget(input: input, region: region, point: .zero, recipient: recipient, window: id, bounds: window)
        }
        for recipient: pid_t in [1, 2] {
            let original = target(a, a, recipient, 90)
            XCTAssertTrue(original.matches(target(a, a, recipient, 90)))
            XCTAssertFalse(original.matches(target(b, a, recipient, 90)))
            XCTAssertFalse(original.matches(target(a, b, recipient, 90)))
            XCTAssertFalse(original.matches(target(a, a, recipient, 91)))
            XCTAssertFalse(original.matches(target(a, a, 3 - recipient, 90)))
        }
    }

    func testTapAndHoldBothWaysAtDifferentFrameRates() {
        for rate in [30, 60, 120] {
            for key: CGKeyCode in [125, 126] {
                var motion = ArrowScroll()
                let sign: Int32 = key == 126 ? 1 : -1
                motion.begin(key: key, at: 0)
                XCTAssertNil(motion.step(at: 0))
                var total: Int32 = 0
                for frame in 1...rate {
                    let step = motion.step(at: Double(frame) / Double(rate)) ?? 0
                    XCTAssertTrue((0...7).contains(sign * step))
                    if frame == 1 { XCTAssertLessThanOrEqual(abs(step), rate == 30 ? 2 : 1) }
                    total += step
                }
                XCTAssertEqual(Double(total), 194 * Double(sign), accuracy: 1)
                motion.release()
                XCTAssertNil(motion.step(at: 3))
                motion.begin(key: key == 125 ? 126 : 125, at: 4)
                XCTAssertEqual(motion.step(at: 10), -sign * 2)
                XCTAssertLessThanOrEqual(abs(motion.step(at: 12) ?? 0), 7)
            }
        }
    }

    func testQuickTapsCompleteOverMultipleFramesWithoutAJump() {
        for key: CGKeyCode in [125, 126] {
            for releaseFrame in 0...7 {
                var motion = ArrowScroll()
                motion.begin(key: key, at: 0)
                var steps = [Int32]()
                for frame in 0...18 {
                    if frame == releaseFrame { motion.release() }
                    steps.append(motion.step(at: Double(frame) / 60) ?? 0)
                }
                XCTAssertEqual(steps[0], 0)
                XCTAssertLessThanOrEqual(abs(steps[1]), 1)
                XCTAssertTrue(steps.allSatisfy { abs($0) <= 4 })
                XCTAssertEqual(steps.reduce(0,+), key == 126 ? 20 : -20)
                XCTAssertNil(motion.key)
            }
        }
    }

    func testTypingPassesOnceAndOnlyClaimedArrowsAndTheirRepeatsAreConsumed() throws {
        var keys = ArrowScrollKeys()
        var starts = 0
        func feed(_ key: CGKeyCode, flags: CGEventFlags = [], down: Bool = true, repeated: Bool = false,
                  accepted: Bool = true) throws -> Bool {
            let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down))
            event.flags = flags
            event.setIntegerValueField(.keyboardEventAutorepeat, value: repeated ? 1 : 0)
            return keys.handle(down ? .keyDown : .keyUp, event) {
                starts += 1
                return accepted ? 0 : nil
            }
        }
        for flags: CGEventFlags in [[], left, right, .maskShift, left.union(.maskShift)] {
            for key in CGKeyCode(0)...127 where key != 125 && key != 126 {
                XCTAssertFalse(try feed(key, flags: flags))
                XCTAssertFalse(try feed(key, flags: flags, repeated: true))
                XCTAssertFalse(try feed(key, flags: flags, down: false))
            }
        }
        for key: CGKeyCode in [125, 126] {
            XCTAssertFalse(try feed(key))
            XCTAssertFalse(try feed(key, flags: right))
            XCTAssertFalse(try feed(key, flags: left, repeated: true))
        }
        XCTAssertEqual(starts, 0)
        XCTAssertFalse(try feed(125, flags: left, accepted: false))
        XCTAssertFalse(try feed(125, down: false))
        XCTAssertTrue(try feed(126, flags: left))
        for _ in 0..<10 { XCTAssertTrue(try feed(126, flags: left, repeated: true)) }
        XCTAssertEqual(starts, 2)
        XCTAssertEqual(keys.motion.key, 126)
        XCTAssertFalse(try feed(9, flags: left)) // paste cancels the hold, still reaches the editor
        XCTAssertNil(keys.motion.key)
        XCTAssertTrue(try feed(126, down: false))
        XCTAssertFalse(try feed(126, down: false))
        XCTAssertFalse(try feed(0))
    }

    func testScrollListenerNeverReceivesMouseOrSelectionEvents() {
        let expected = [CGEventType.keyDown, .keyUp, .flagsChanged]
            .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        XCTAssertEqual(ArrowScrollKeys.mask, expected)
    }

    func testMainAndSideAnchorsStayAboveDraftAndWithinSamePane() throws {
        for pane in [CGRect(x: -1400, y: -365, width: 820, height: 945),
                     CGRect(x: -580, y: -365, width: 480, height: 945)] {
            let input = CGRect(x: pane.minX + 24, y: 476, width: pane.width - 48, height: 42)
            let point = try XCTUnwrap(ArrowScroll.anchor(window: window, pane: pane, input: input))
            XCTAssertTrue(pane.contains(point))
            XCTAssertLessThan(point.y, input.minY)
            XCTAssertNil(ArrowScroll.anchor(window: window, pane: pane, input: input.offsetBy(dx: 910, dy: 0)))
            XCTAssertNil(ArrowScroll.anchor(window: window, pane: pane, input: input.offsetBy(dx: 0, dy: -800)))
            XCTAssertNil(ArrowScroll.anchor(window: .zero, pane: pane, input: input))
        }
    }

    func testWindowTargetedPreciseWheelWithoutCommandOrPointerMotion() throws {
        _ = NSApplication.shared
        let id: CGWindowID = 1_234_567
        for delta: Int32 in [-28, -3, 4, 28] {
            let p = CGPoint(x: -240, y: 20)
            let e = try XCTUnwrap(ArrowScroll.wheel(delta, at: p, window: id, bounds: window))
            XCTAssertEqual(e.type, .scrollWheel)
            XCTAssertEqual(e.flags, [])
            XCTAssertEqual(e.location, CGPoint(x: 1360, y: 420))
            let event = try XCTUnwrap(NSEvent(cgEvent: e))
            XCTAssertEqual(event.windowNumber, Int(id))
            XCTAssertTrue(event.hasPreciseScrollingDeltas)
            XCTAssertEqual(event.scrollingDeltaY, CGFloat(delta))
            XCTAssertEqual(event.scrollingDeltaX, 0)
        }
        XCTAssertNil(ArrowScroll.wheel(15, at: .zero, window: id, bounds: window))
        XCTAssertNil(ArrowScroll.wheel(15, at: CGPoint(x: -240, y: 20), window: 0, bounds: window))
    }

    func testPreferenceIsOptOutAndIndependentOfClickFocus() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "focusInputOnChatClick")
        let controller = ArrowScrollController(defaults: defaults)
        XCTAssertTrue(controller.enabled)
        controller.enabled = false
        XCTAssertFalse(ArrowScrollController(defaults: defaults).enabled)
        controller.enabled = true
        XCTAssertFalse(defaults.bool(forKey: "focusInputOnChatClick"))
    }
}
