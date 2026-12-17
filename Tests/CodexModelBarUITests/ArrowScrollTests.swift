import CodexNativeControls
import AppKit
import XCTest
@testable import CodexModelBar

final class ArrowScrollTests: XCTestCase {
    private let left: CGEventFlags = [.maskCommand, .init(rawValue: 0x08)]
    private let right: CGEventFlags = [.maskCommand, .init(rawValue: 0x10)]
    private let window = CGRect(x: -1600, y: -400, width: 1500, height: 1000)
    private let expectedStep = 1_440.0
    private let expectedStart = 1_200.0
    private var quickSpeeds: [Double] { [expectedStart / expectedStep, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9] }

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
        for key: CGKeyCode in [0, 1, 2, 13, 36, 53] { XCTAssertNil(ArrowScroll.direction(key)) }
    }

    func testPointerWheelMatchesBothAxesWithoutNavigationOrTyping() throws {
        for (key, sign) in [(123, 1), (124, -1), (125, -1), (126, 1)] {
            let code = CGKeyCode(key)
            var keys = ArrowScrollKeys(bothCommands: true, horizontal: true)
            let both = left.union(right)
            for flags in [[], left, right, both.union(.maskShift), both.union(.maskAlternate), both.union(.maskControl)] {
                XCTAssertFalse(try feed(&keys, .keyDown, at: 10, key: code, flags: flags))
                XCTAssertFalse(try feed(&keys, .keyUp, at: 11, key: code, flags: flags))
            }
            for raw: CGKeyCode in [0, 1, 2, 13] {
                XCTAssertFalse(try feed(&keys, .keyDown, at: 12, key: raw, flags: both))
            }
            XCTAssertTrue(try feed(&keys, .keyDown, at: 30, key: code, flags: both))
            XCTAssertTrue(try feed(&keys, .keyUp, at: 80, key: code, flags: both))
            XCTAssertTrue(try feed(&keys, .keyDown, at: 160, key: code, flags: both))
            XCTAssertEqual(keys.motion.tier.multiplier, 2.5)
            let step = try XCTUnwrap(keys.motion.step(at: 0.160 + 1.0 / 60))
            XCTAssertEqual(step, Int32(sign * 60))
            let point = CGPoint(x: -530, y: 325)
            let wheel = try XCTUnwrap(ArrowScroll.pointerWheel(step, key: code, at: point))
            XCTAssertEqual(wheel.type, .scrollWheel)
            XCTAssertTrue(wheel.flags.isEmpty)
            XCTAssertEqual(wheel.location, point)
            XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), key < 125 ? 0 : Int64(step))
            XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), key < 125 ? Int64(step) : 0)
            XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventScrollPhase), 0)
            XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventMomentumPhase), 0)
        }
    }

    func testSingleCommandHorizontalAlwaysNavigatesAndLegacyTargetsStayVertical() throws {
        for code: CGKeyCode in [123,124] {
            var legacy = ArrowScrollKeys()
            var compatible = ArrowScrollKeys(bothCommands: false, horizontal: true)
            XCTAssertFalse(try feed(&legacy, .keyDown, at: 1, key: code, flags: left.union(right)))
            XCTAssertFalse(try feed(&compatible, .keyDown, at: 1, key: code, flags: left))
            XCTAssertTrue(try feed(&compatible, .keyDown, at: 2, key: code, flags: left.union(right)))
            XCTAssertFalse(try feed(&compatible, .flagsChanged, at: 3, flags: left))
            XCTAssertFalse(compatible.canContinue)
        }
        XCTAssertNil(ArrowScroll.pointerWheel(2, key: 13, at: .zero))
        XCTAssertNil(ArrowScroll.pointerWheel(0, key: 126, at: .zero))
    }

    func testBothCommandShortcutLeavesSingleCommandNavigationAndTypingAlone() throws {
        for key: CGKeyCode in [125, 126] {
            var keys = ArrowScrollKeys(bothCommands: true)
            let both = left.union(right)
            for flags in [left, right, [], both.union(.maskShift), both.union(.maskControl)] {
                XCTAssertFalse(try feed(&keys, .keyDown, at: 1, key: key, flags: flags))
            }
            for letter: CGKeyCode in [1, 13] {
                XCTAssertFalse(try feed(&keys, .keyDown, at: 5, key: letter, flags: both))
            }
            XCTAssertTrue(try feed(&keys, .keyDown, at: 10, key: key, flags: both))
            XCTAssertTrue(try feed(&keys, .keyUp, at: 50, key: key, flags: both))
            XCTAssertTrue(try feed(&keys, .keyDown, at: 150, key: key, flags: both))
            XCTAssertEqual(keys.motion.tier.multiplier, 2.5)
            XCTAssertFalse(try feed(&keys, .flagsChanged, at: 200, flags: left))
            XCTAssertFalse(keys.canContinue)
            XCTAssertTrue(try feed(&keys, .keyUp, at: 205, key: key, flags: left))
        }
    }

    func testRemappedHoldSurvivesMissingRightKeyStateAndStillStopsOnRelease() throws {
        let both = left.union(right)
        for code: CGKeyCode in [123, 124, 125, 126] {
            var keys = ArrowScrollKeys(bothCommands: true, horizontal: true)
            XCTAssertTrue(try feed(&keys, .keyDown, at: 0, key: code, flags: both))
            let held: (CGKeyCode) -> Bool = { $0 == code || $0 == 55 }
            XCTAssertTrue(keys.stillHeld(flags: both, isDown: held))
            XCTAssertTrue(keys.stillHeld(flags: both, isDown: { $0 == code || $0 == 54 }))
            XCTAssertFalse(keys.stillHeld(flags: both, isDown: { $0 == code }))
            XCTAssertFalse(keys.stillHeld(flags: left, isDown: held))
            XCTAssertFalse(keys.stillHeld(flags: right, isDown: held))
            XCTAssertFalse(keys.stillHeld(flags: both.union(.maskShift), isDown: held))
            XCTAssertFalse(keys.stillHeld(flags: both, isDown: { $0 != code }))
            XCTAssertFalse(keys.stillHeld(flags: .maskCommand, isDown: held))
            XCTAssertTrue(keys.stillHeld(flags: .maskCommand, isDown: { _ in true }))
            var travel = 0
            for frame in 1...120 {
                if !keys.stillHeld(flags: both, isDown: held) { keys.releaseMotion() }
                travel += abs(Int(keys.motion.step(at: Double(frame) / 60) ?? 0))
            }
            XCTAssertEqual(travel, 5_280)
            XCTAssertTrue(try feed(&keys, .keyUp, at: 2000, key: code, flags: both))
            XCTAssertNil(keys.motion.step(at: 2.01))
            XCTAssertTrue(try feed(&keys, .keyDown, at: 2100, key: code, flags: both))
            XCTAssertEqual(keys.motion.tier.multiplier, 3 + expectedStart / expectedStep, accuracy: 0.001)
            XCTAssertEqual(abs(try XCTUnwrap(keys.motion.step(at: 2.1 + 1.0 / 60))), 92)
        }
    }

    func testHoldEndsEvenIfKeyUpWasDeliveredToADifferentApp() {
        XCTAssertTrue(ArrowScroll.canHold(arrowDown: true, leftDown: true, flags: .maskCommand))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: false, leftDown: true, flags: left))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: true, leftDown: false, flags: right))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: true, leftDown: true, flags: left.union(.maskShift)))
        XCTAssertFalse(ArrowScroll.canHold(arrowDown: true, leftDown: true, flags: []))
    }

    func testDisabledListenerDropsHeldArrowAndBoostBeforeResuming() throws {
        for type: CGEventType in [.tapDisabledByTimeout, .tapDisabledByUserInput] {
            var keys = ArrowScrollKeys()
            try feed(&keys, .keyDown, at: 100)
            try feed(&keys, .keyUp, at: 150)
            try feed(&keys, .keyDown, at: 200)
            XCTAssertEqual(keys.motion.tier.multiplier, 2.5)
            XCTAssertFalse(try feed(&keys, type, at: 210))
            XCTAssertNil(keys.motion.key)
            XCTAssertFalse(keys.canContinue)
            XCTAssertFalse(try feed(&keys, .keyDown, at: 215, repeated: true))
            XCTAssertTrue(try feed(&keys, .keyDown, at: 240))
            XCTAssertEqual(keys.motion.tier, .normal)
        }
    }

    func testSessionCannotRedirectToAnotherPaneWindowOrKeyboardOwner() {
        let a = AXUIElementCreateApplication(1), b = AXUIElementCreateApplication(2)
        func target(_ input: AXUIElement, _ region: AXUIElement, _ recipient: pid_t, _ id: CGWindowID) -> ArrowScrollTarget {
            ArrowScrollTarget(input: input, region: region, points: [.zero], recipient: recipient, window: id, bounds: window)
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

    func testExistingScrollContextFollowsOutlineWithoutAnotherLayoutOrTrustPoll() {
        let visible = ComposerOutline.VisibleInput()
        let context = ArrowScrollTarget.Context(pid: 11, flowPID: 12, window: 90, bounds: window, visibleInput: visible)
        let main = AXUIElementCreateApplication(11), side = AXUIElementCreateApplication(12)
        let page = AXUIElementCreateApplication(13)
        func resolve(_ focus: AXUIElement?, _ role: String?, _ confirmed: Bool) -> AXUIElement? {
            context.candidate(focus: focus, role: role, known: context.visibleInput.current,
                              isFocused: { _ in confirmed })
        }
        XCTAssertNil(context.visibleInput.current)
        visible.publish(main)
        XCTAssertTrue(resolve(page, "AXGroup", true) === main)
        visible.publish(side)
        XCTAssertTrue(resolve(page, "AXWebArea", true) === side)
        XCTAssertTrue(resolve(nil, nil, true) === side)
        XCTAssertNil(resolve(page, "AXGroup", false))
        XCTAssertNil(resolve(page, "AXButton", true))
        XCTAssertTrue(resolve(main, "AXTextArea", false) === main)
        visible.publish(nil)
        XCTAssertNil(resolve(page, "AXGroup", true))
        XCTAssertTrue(resolve(side, "AXTextArea", false) === side)
    }

    func testHoldStopsOnNewOutlineBeforePeriodicRecheck() {
        let main = AXUIElementCreateApplication(11), side = AXUIElementCreateApplication(12)
        var hold = ArrowScrollTarget.Hold(outline: main)
        XCTAssertTrue(hold.allows(main, for: side)) // Direct focus ahead of paint.
        XCTAssertTrue(hold.allows(side, for: side))
        XCTAssertFalse(hold.allows(main, for: side))
        hold = ArrowScrollTarget.Hold()
        XCTAssertTrue(hold.allows(nil, for: main))
        XCTAssertFalse(hold.allows(side, for: main))
    }

    func testTransientHoldReadRequiresFreshProofBeforeResuming() {
        let input = AXUIElementCreateApplication(11), region = AXUIElementCreateApplication(12)
        let target = ArrowScrollTarget(input: input, region: region, points: [.zero], recipient: 11,
                                       window: 90, bounds: window)
        var hold = ArrowScrollTarget.Hold()
        for reason: ArrowScrollTarget.Miss in [.busy, .timeout, .keyboardOwner] {
            XCTAssertEqual(hold.check(.failure(reason), against: target, at: 1, released: false), .pause)
            XCTAssertEqual(hold.check(.success(target), against: target, at: 1.2, released: false), .resume)
            XCTAssertNil(hold.pausedAt)
        }
        let other = ArrowScrollTarget(input: region, region: region, points: [.zero], recipient: 11,
                                      window: 90, bounds: window)
        XCTAssertEqual(hold.check(.failure(.timeout), against: target, at: 2, released: false), .pause)
        for reason: ArrowScrollTarget.Miss in [.flowEditor, .focus, .composer, .conversation, .window, .geometry] {
            XCTAssertEqual(hold.check(.failure(reason), against: target, at: 2.1, released: false), .stop)
        }
        XCTAssertEqual(hold.check(.success(other), against: target, at: 2.1, released: false), .stop)
        XCTAssertEqual(hold.check(.success(target), against: target, at: 2.1, released: true), .stop)
        XCTAssertEqual(hold.check(.failure(.busy), against: target, at: 2.2, released: false), .pause)
        XCTAssertEqual(hold.check(.success(target), against: target, at: 2.25, released: false), .resume)
    }

    func testFirstHoldSurvivesTheObservedCodexTimeoutSequence() {
        let target = ArrowScrollTarget(input: AXUIElementCreateApplication(11), region: AXUIElementCreateApplication(12),
                                       points: [.zero], recipient: 11, window: 90, bounds: window)
        var hold = ArrowScrollTarget.Hold()
        // Observed on the M4. First wheel at 24 ms, AX timeouts 748 and 1,081 ms after the start log.
        XCTAssertEqual(hold.check(.success(target), against: target, at: 0.024, released: false), .resume)
        XCTAssertEqual(hold.check(.failure(.timeout), against: target, at: 0.748, released: false), .pause)
        XCTAssertEqual(hold.check(.failure(.timeout), against: target, at: 1.081, released: false), .pause)
        XCTAssertEqual(hold.check(.success(target), against: target, at: 1.14, released: false), .resume)
        XCTAssertNil(hold.pausedAt)
        XCTAssertEqual(hold.check(.failure(.timeout), against: target, at: 1.5, released: false), .pause)
        XCTAssertEqual(hold.check(.success(target), against: target, at: 2.2, released: true), .stop)
    }

    func testHoldAfterAStallResumesAtOneFramesDistanceWithoutBoostingSpeed() {
        for key: CGKeyCode in [125,126] {
            for tier in [ArrowScroll.Tier.normal, .normal.next, .normal.next.next] {
                var motion = ArrowScroll()
                motion.begin(key: key, at: 0, tier: tier)
                for n in 1...42 { _ = motion.step(at: Double(n)/60) }
                var uninterrupted = motion
                let expected = uninterrupted.step(at: 43.0/60)
                XCTAssertEqual(motion.step(at: 4, resuming: true), expected)
                XCTAssertEqual(motion.reachedTier, uninterrupted.reachedTier)
            }
        }
    }

    func testStuckOwnerReadCannotQueueMoreReadsOrDeliverLateResults() {
        let resolver = ArrowScrollTarget.Resolver()
        let release = DispatchSemaphore(value: 0)
        let finished = expectation(description: "Return late after the key callback")
        defer { release.signal() }
        let result = resolver.bounded { _ in
            _ = release.wait(timeout: .now() + 2)
            finished.fulfill()
            return .failure(.focus)
        }
        guard case .failure(.timeout) = result else { return XCTFail("Unbounded keyboard read") }
        let next = resolver.bounded { _ in XCTFail("Enqueued a second blocked read"); return .failure(.focus) }
        guard case .failure(.busy) = next else { return XCTFail("Overlapping keyboard reads") }
        release.signal()
        wait(for: [finished], timeout: 1)
    }

    // Growing a draft or showing a chip moves the safe point, not the pane. — GPT-6.3 Astra
    func testHeldScrollCanReaimWithinTheSameConversation() {
        let input = AXUIElementCreateApplication(11), region = AXUIElementCreateApplication(12)
        let original = ArrowScrollTarget(input: input, region: region, points: [.zero], recipient: 11,
                                         window: 90, bounds: window)
        let moved = CGPoint(x: -470, y: 102)
        let resized = ArrowScrollTarget(input: input, region: region, points: [moved], recipient: 11,
                                        window: 90, bounds: window)
        XCTAssertTrue(original.matches(resized))
        var aim = ArrowScroll.Aim()
        XCTAssertEqual(aim.check(original.points, at: 0, revalidate: false) { _ in true }, .verified(.zero))
        XCTAssertEqual(aim.check(resized.points, at: 0.1, revalidate: true) { $0 == moved }, .verified(moved))
    }

    func testTapAndHoldAllDirectionsAtDifferentFrameRates() {
        for rate in [30, 60, 120] {
            for (key, opposite) in [(123, 124), (124, 123), (125, 126), (126, 125)] {
                var motion = ArrowScroll()
                let sign: Int32 = key == 123 || key == 126 ? 1 : -1
                motion.begin(key: CGKeyCode(key), at: 0, accelerates: false)
                XCTAssertNil(motion.step(at: 0))
                var total: Int32 = 0
                for frame in 1...rate {
                    let step = motion.step(at: Double(frame) / Double(rate)) ?? 0
                    XCTAssertEqual(sign * step, Int32(expectedStart / Double(rate)))
                    total += step
                }
                XCTAssertEqual(Double(total), expectedStart * Double(sign), accuracy: 1)
                motion.release()
                XCTAssertNil(motion.step(at: 3))
                motion.begin(key: CGKeyCode(opposite), at: 4)
                XCTAssertEqual(motion.step(at: 10), -sign * 41)
                XCTAssertLessThanOrEqual(abs(motion.step(at: 12) ?? 0), 43)
            }
        }
    }

    func testReleaseBeforeFirstMovementStillFinishesASmallTap() {
        for key: CGKeyCode in [125, 126] {
            for releaseFrame in 0...1 {
                var motion = ArrowScroll()
                motion.begin(key: key, at: 0)
                var steps = [Int32]()
                for frame in 0...18 {
                    if frame == releaseFrame || frame == 3 { motion.release() }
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
                return accepted ? .init(time: 0, continuesTarget: true) : nil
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

    /// Replay the actual handler with local event objects. Nothing is posted to a keyboard. — GPT-6.3 Astra
    @discardableResult
    private func feed(_ keys: inout ArrowScrollKeys, _ type: CGEventType, at ms: UInt64,
                      key: CGKeyCode = 125, flags: CGEventFlags? = nil, repeated: Bool = false,
                      sameTarget: Bool = true, admitted: Bool = true, accelerates: Bool = true) throws -> Bool {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: type == .keyDown))
        event.flags = flags ?? left
        event.timestamp = ms * 1_000_000
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeated ? 1 : 0)
        return keys.handle(type, event) {
            XCTAssertFalse(repeated)
            return admitted ? .init(time: Double(ms) / 1000, continuesTarget: sameTarget, accelerates: accelerates) : nil
        }
    }

    func testQuickPressesAndLiftingAfterLongHoldsStepUpAndCapInBothDirections() throws {
        for key: CGKeyCode in [125, 126] {
            var keys = ArrowScrollKeys()
            var ms: UInt64 = 100
            for index in 0...12 {
                XCTAssertTrue(try feed(&keys, .keyDown, at: ms, key: key, accelerates: false))
                let expected = quickSpeeds[min(index, quickSpeeds.count - 1)]
                XCTAssertEqual(keys.motion.tier.multiplier, expected)
                if index >= 2 {
                    for frame in 1...120 {
                        _ = keys.motion.step(at: Double(ms) / 1000 + Double(frame) / 60)
                    }
                    XCTAssertTrue(try feed(&keys, .keyDown, at: ms + 2000, key: key, repeated: true))
                    XCTAssertEqual(keys.motion.tier.multiplier, expected)
                    ms += 2000
                }
                ms += 45
                XCTAssertTrue(try feed(&keys, .keyUp, at: ms, key: key))
                if index >= 2 { XCTAssertNil(keys.motion.key) }
                // The timer ends and drops its motion, the physical press history survives.
                keys.motion = ArrowScroll()
                ms += index == 3 ? 450 : 140
            }
            XCTAssertTrue(try feed(&keys, .keyDown, at: ms + 451, key: key))
            XCTAssertEqual(keys.motion.tier, .normal)
        }
    }

    func testNewGestureNeverBorrowsSpeedFromAnEarlierOne() throws {
        for interruption in ["direction", "command", "typing", "refused", "changed target", "shift", "no lift", "older"] {
            var keys = ArrowScrollKeys()
            try feed(&keys, .keyDown, at: 100)
            try feed(&keys, .keyUp, at: 180)
            try feed(&keys, .keyDown, at: 240)
            XCTAssertEqual(keys.motion.tier.multiplier, 2.5)
            if interruption != "no lift" { try feed(&keys, .keyUp, at: 290) }
            switch interruption {
            case "command": try feed(&keys, .flagsChanged, at: 315, flags: [])
            case "shift": try feed(&keys, .flagsChanged, at: 315, flags: left.union(.maskShift))
            case "typing": XCTAssertFalse(try feed(&keys, .keyDown, at: 315, key: 0, flags: []))
            case "refused": XCTAssertFalse(try feed(&keys, .keyDown, at: 315, admitted: false))
            default: break
            }
            try feed(&keys, .keyDown, at: interruption == "older" ? 289 : 360,
                     key: interruption == "direction" ? 126 : 125, sameTarget: interruption != "changed target")
            XCTAssertEqual(keys.motion.tier, .normal, interruption)
        }
    }

    func testAllNineSpeedsStartImmediatelyAndStopOnRelease() {
        var tier = ArrowScroll.Tier.normal
        for speed in quickSpeeds {
            for key: CGKeyCode in [125, 126] {
                for rate in [30, 60, 120] {
                    var motion = ArrowScroll()
                    motion.begin(key: key, at: 0, tier: tier, accelerates: false)
                    XCTAssertNil(motion.step(at: 0))
                    var travel: Int32 = 0
                    for frame in 1...(2 * rate) {
                        let step = abs(motion.step(at: Double(frame) / Double(rate)) ?? 0)
                        if frame == 1 {
                            XCTAssertEqual(step, Int32(expectedStep * speed / Double(rate)))
                        }
                        XCTAssertLessThanOrEqual(step, Int32(ceil(expectedStep * 9 / Double(rate))))
                        if frame > rate { travel += step }
                    }
                    XCTAssertEqual(Double(travel), expectedStep * speed, accuracy: 1)
                    motion.release()
                    XCTAssertNil(motion.step(at: 2.1))
                    motion.begin(key: key, at: 3, tier: tier)
                    motion.release()
                    let tap = (1...rate).map { abs(motion.step(at: 3 + Double($0) / Double(rate)) ?? 0) }
                    XCTAssertEqual(tap.reduce(0,+), 20)
                    XCTAssertNil(motion.key)
                }
            }
            tier = tier.next
        }
    }

    // Ethan wants to feel the second press, even on a short read. — GPT-6.3 Astra
    func testShortRepeatedHoldsSkipTheTapRamp() {
        var tier = ArrowScroll.Tier.normal
        for distance: Int32 in [595, 1_440, 2_016, 2_592] {
            var motion = ArrowScroll()
            motion.begin(key: 126, at: 0, tier: tier)
            var total: Int32 = 0
            for frame in 1...24 {
                total += motion.step(at: Double(frame) / 60) ?? 0
                if frame == 6 { XCTAssertEqual(total, tier == .normal ? 127 : distance / 4) }
            }
            XCTAssertEqual(total, distance)
            tier = tier.next
        }
    }

    func testFirstHoldStartsAtBaseAndAcceleratesFromTheFirstFrame() {
        for key: CGKeyCode in [123, 124, 125, 126] {
            for rate in [30, 60, 120] {
                var motion = ArrowScroll()
                motion.begin(key: key, at: 0)
                var total = 0
                for frame in 1...rate {
                    let t = Double(frame) / Double(rate)
                    let delta = abs(Int(motion.step(at: t) ?? 0))
                    if frame == 1 { XCTAssertEqual(delta, [30: 41, 60: 20, 120: 10][rate]) }
                    total += delta
                    XCTAssertEqual(motion.reachedTier.multiplier, expectedStart / expectedStep + t, accuracy: 0.001)
                }
                XCTAssertEqual(total, 1_920)
                motion.release()
                XCTAssertNil(motion.step(at: 1.1))
            }
        }
    }

    func testHoldAcceleratesAndCoastsWithoutCatchUp() {
        for rate in [30, 60, 120] {
            for key: CGKeyCode in [125, 126] {
                var motion = ArrowScroll()
                motion.begin(key: key, at: 0)
                var distance = 0
                for frame in 1...(rate * 11) {
                    let t = Double(frame) / Double(rate)
                    let step = abs(Int(motion.step(at: t) ?? 0))
                    XCTAssertLessThanOrEqual(step, Int(expectedStep) * 9 / rate)
                    distance += step
                    if t == 0.5 { XCTAssertEqual(distance, 780) }
                    if t == 2 { XCTAssertEqual(motion.reachedTier.multiplier, 2 + expectedStart / expectedStep, accuracy: 0.001) }
                    if t > 8.2 { XCTAssertEqual(step, Int(expectedStep) * 9 / rate) }
                }
                XCTAssertEqual(motion.reachedTier.multiplier, 9)
                XCTAssertLessThanOrEqual(abs(motion.step(at: 100) ?? 0), Int32(expectedStep * 9 / 30))
                motion.release()
                XCTAssertNil(motion.step(at: 101))
            }
        }
    }

    func testQuickLiftBoostsFromReachedSpeedWithEitherKeyUpOrdering() throws {
        for earlyRelease in [false, true] {
            var keys = ArrowScrollKeys()
            try feed(&keys, .keyDown, at: 0)
            for frame in 1...120 { _ = keys.motion.step(at: Double(frame) / 60) }
            if earlyRelease {
                keys.releaseMotion()
                keys.motion = ArrowScroll()
            }
            try feed(&keys, .keyUp, at: 2010)
            try feed(&keys, .keyDown, at: 2310)
            XCTAssertEqual(keys.motion.tier.multiplier, 3 + expectedStart / expectedStep, accuracy: 0.001)
            XCTAssertEqual(keys.motion.step(at: 2.31 + 1.0 / 60), -92)
            try feed(&keys, .keyUp, at: 2350)
            try feed(&keys, .keyDown, at: 2900)
            XCTAssertEqual(keys.motion.tier, .normal)
        }
    }

    func testResumedHoldsStartAtFullNewSpeedWithoutCountingTheLift() throws {
        for key: CGKeyCode in [125, 126] {
            for rate in [30, 60, 120] {
                var keys = ArrowScrollKeys()
                let sign = key == 125 ? -1 : 1
                for press in 0...10 {
                    let ms = UInt64(press * 850)
                    try feed(&keys, .keyDown, at: ms, key: key, accelerates: false)
                    let start = Double(ms) / 1000
                    XCTAssertNil(keys.motion.step(at: start))
                    for frame in 1...(rate * 2 / 5) {
                        let dy = keys.motion.step(at: start + Double(frame) / Double(rate)) ?? 0
                        let speed = quickSpeeds[min(press, quickSpeeds.count - 1)]
                        XCTAssertEqual(dy, Int32(Double(sign) * expectedStep * speed / Double(rate)))
                    }
                    try feed(&keys, .keyUp, at: ms + 400, key: key)
                    XCTAssertNil(keys.motion.key)
                    keys.motion = ArrowScroll()
                }
                try feed(&keys, .keyDown, at: 9351, key: key, accelerates: false)
                XCTAssertEqual(keys.motion.tier, .normal)
                XCTAssertEqual(keys.motion.step(at: 9.351 + 1 / Double(rate)), Int32((Double(sign) * expectedStart / Double(rate)).rounded()))
            }
        }
    }

    func testLiftStopsResumedMotionEvenAfterOneFrameAndRejectsChangedTargets() throws {
        for newPane in [true, false] {
            var keys = ArrowScrollKeys()
            try feed(&keys, .keyDown, at: 0)
            for frame in 1...30 { _ = keys.motion.step(at: Double(frame) / 60) }
            try feed(&keys, .keyUp, at: 500)
            try feed(&keys, .keyDown, at: 600)
            XCTAssertEqual(keys.motion.step(at: 0.6 + 1.0 / 120), -30)
            try feed(&keys, .keyUp, at: 610)
            XCTAssertNil(keys.motion.step(at: 0.62))
            try feed(&keys, .keyDown, at: 700, sameTarget: !newPane)
            XCTAssertEqual(keys.motion.step(at: 0.7 + 1.0 / 60), newPane ? -20 : -84)
        }
    }

    func testEarlySecondAndThirdPressHoldTheirSelectedSpeed() throws {
        for key in [CGKeyCode(125), 126] {
            for presses in [2, 3] {
                for rate in [30, 60, 120] {
                    var keys = ArrowScrollKeys()
                    for i in 0..<(presses - 1) {
                        let ms = UInt64(i * 100)
                        try feed(&keys, .keyDown, at: ms, key: key)
                        _ = keys.motion.step(at: Double(ms) / 1000 + 1.0 / Double(rate))
                        try feed(&keys, .keyUp, at: ms + 40, key: key)
                    }
                    let ms = UInt64((presses - 1) * 100)
                    try feed(&keys, .keyDown, at: ms, key: key)
                    let start = Double(ms) / 1000
                    XCTAssertNil(keys.motion.step(at: start))
                    var travel: Int32 = 0
                    let speed = quickSpeeds[presses - 1]
                    let step = Int32((key == 125 ? -expectedStep : expectedStep) * speed / Double(rate))
                    for frame in 1...(rate * 2) {
                        let dy = keys.motion.step(at: start + Double(frame) / Double(rate)) ?? 0
                        if frame == 1 || frame == rate * 2 { XCTAssertEqual(dy, step) }
                        travel += dy
                    }
                    XCTAssertEqual(travel, step * Int32(rate * 2))
                    XCTAssertEqual(keys.motion.reachedTier.multiplier, speed)
                }
            }
        }
    }

    func testDoublePressHasAFloorWithoutLosingAnEarnedBoost() {
        for (earned, expected) in [(expectedStart / expectedStep, 2.5), (1.0, 2.5), (1.05, 2.5), (1.5, 2.5), (1.75, 2.75), (2.25, 3.25), (8.5, 9.0)] {
            let speed = ArrowScroll.Tier.normal.raised(by: earned - expectedStart / expectedStep)
            XCTAssertEqual(speed.next.multiplier, expected, accuracy: 0.001)
        }
    }

    func testShortHoldStopsExactlyOnReleaseAfterAnyMovingFrame() {
        for rate in [30, 60, 120] {
            for last in 1...7 {
                var motion = ArrowScroll()
                motion.begin(key: 125, at: 0)
                for frame in 1...last {
                    XCTAssertLessThan(motion.step(at: Double(frame) / Double(rate)) ?? 0, 0)
                }
                motion.release()
                XCTAssertNil(motion.key)
                XCTAssertNil(motion.step(at: 1))
            }
        }
    }

    func testRepeatedTapsWithoutSpeedStepsStaySmall() throws {
        var keys = ArrowScrollKeys()
        for ms: UInt64 in [0, 200, 400] {
            try feed(&keys, .keyDown, at: ms, sameTarget: false) // Controller sets this when speed steps are off.
            let start = Double(ms) / 1000
            var travel: Int32 = 0
            for i in 1...11 {
                if i == 1 { try feed(&keys, .keyUp, at: ms + 10) }
                let dy = keys.motion.step(at: start + Double(i) / 60) ?? 0
                XCTAssertLessThanOrEqual(abs(dy), 4)
                travel += dy
            }
            XCTAssertEqual(travel, -20)
        }
    }

    func testManualSpeedKeepsFirstHoldsEarnedSpeedThenResetsOnPause() throws {
        var keys = ArrowScrollKeys()
        try feed(&keys, .keyDown, at: 0)
        for i in 1...120 { _ = keys.motion.step(at: Double(i) / 60) }
        try feed(&keys, .keyUp, at: 2000)
        try feed(&keys, .keyDown, at: 2100)
        for i in 1...120 {
            XCTAssertEqual(keys.motion.step(at: 2.1 + Double(i) / 60), -92)
        }
        try feed(&keys, .keyUp, at: 4100)
        try feed(&keys, .keyDown, at: 4200)
        XCTAssertEqual(keys.motion.step(at: 4.2 + 1.0 / 60), -116)
        try feed(&keys, .keyUp, at: 4250)
        try feed(&keys, .keyDown, at: 4701)
        for i in 1...120 { _ = keys.motion.step(at: 4.701 + Double(i) / 60) }
        XCTAssertEqual(keys.motion.reachedTier.multiplier, 2 + expectedStart / expectedStep, accuracy: 0.001)
    }

    func testScrollListenerNeverReceivesMouseOrSelectionEvents() {
        let expected = [CGEventType.keyDown, .keyUp, .flagsChanged]
            .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        XCTAssertEqual(ArrowScrollKeys.mask, expected)
    }

    func testTallSummaryPanelCannotTakeTheConversationWheel() throws {
        // Actual failed layout, in window-relative points. Only the structures matter.
        let bounds = CGRect(x: 0, y: 0, width: 1719, height: 1177)
        let pane = CGRect(x: 370, y: 0, width: 1349, height: 1177)
        let input = CGRect(x: 534, y: 1077, width: 713, height: 40)
        let summary = CGRect(x: 1411, y: 50, width: 308, height: 944)
        let rail = CGRect(x: 386, y: 0, width: 36, height: 1177)
        XCTAssertTrue(summary.contains(CGPoint(x: pane.maxX - 20, y: input.minY / 2)))
        let points = ArrowScroll.anchors(window: bounds, pane: pane, input: input)
        let p = try XCTUnwrap(points.first)
        XCTAssertEqual(p.x, 1263)
        XCTAssertTrue(points.allSatisfy { pane.contains($0) && !rail.contains($0) && !summary.contains($0) })
        var aim = ArrowScroll.Aim()
        XCTAssertEqual(aim.check(points, at: 0, revalidate: false) { _ in false }, .pending)
        XCTAssertEqual(aim.check(points, at: 0.04, revalidate: false) { $0 == p }, .verified(p))
        XCTAssertEqual(aim.check(points, at: 0.06, revalidate: false) { _ in XCTFail(); return false }, .verified(p))
        // A panel appears during the hold. No unconfirmed wheel event may be posted.
        XCTAssertEqual(aim.check(points, at: 0.1, revalidate: true) { _ in false }, .pending)
        XCTAssertEqual(aim.check(points, at: 0.16, revalidate: false) { _ in false }, .pending)
        XCTAssertEqual(aim.check(points, at: 0.18, revalidate: false) { $0 != p }, .verified(points[1]))
        var blocked = ArrowScroll.Aim()
        for frame in 0...20 {
            let result = blocked.check(points, at: Double(frame) / 60, revalidate: false) { _ in false }
            if case .verified = result { XCTFail("No point is inside the transcript") }
            if frame == 20 { XCTAssertEqual(result, .blocked) }
        }
    }

    func testMainAndSideAnchorsStayAboveDraftAndWithinSamePane() throws {
        for pane in [CGRect(x: -1400, y: -365, width: 820, height: 945),
                     CGRect(x: -580, y: -365, width: 480, height: 945)] {
            let input = CGRect(x: pane.minX + 24, y: 476, width: pane.width - 48, height: 42)
            let point = try XCTUnwrap(ArrowScroll.anchors(window: window, pane: pane, input: input).first)
            XCTAssertTrue(pane.contains(point))
            XCTAssertLessThan(point.y, input.minY)
            XCTAssertTrue(ArrowScroll.anchors(window: window, pane: pane, input: input.offsetBy(dx: 910, dy: 0)).isEmpty)
            XCTAssertTrue(ArrowScroll.anchors(window: window, pane: pane, input: input.offsetBy(dx: 0, dy: -800)).isEmpty)
            XCTAssertTrue(ArrowScroll.anchors(window: .zero, pane: pane, input: input).isEmpty)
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
