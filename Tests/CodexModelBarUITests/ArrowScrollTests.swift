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
                XCTAssertNil(motion.step(at: 0))
                XCTAssertEqual(motion.begin(key: key, at: 0), sign * 28)
                var total: Int32 = 0
                for f in 1...rate {
                    let step = motion.step(at: Double(f) / Double(rate)) ?? 0
                    XCTAssertTrue((1...7).contains(sign * step))
                    total += step
                }
                XCTAssertEqual(Double(total), 210 * Double(sign), accuracy: 1)
                XCTAssertEqual(motion.begin(key: key == 125 ? 126 : 125, at: 4), -sign * 28)
                XCTAssertEqual(motion.step(at: 10), -sign * 7)
            }
        }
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
