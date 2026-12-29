import XCTest
@testable import CodexModelBarCore

final class ResponseSpeedTests: XCTestCase {
    func testClosedAstraButtonOverridesTheOtherChatsDefaultInBothDirections() {
        // Actual Codex 26.1218 AX samples. Extra High has the same title and no
        // image child in both states. High and Max have different text widths.
        let samples: [(CGFloat, CGFloat, CGFloat, CGFloat, ResponseSpeed)] = [
            (172, 9, 100, 63, .standard), (190, 27, 118, 63, .fast),
            (188, 27, 116, 63, .fast), (155, 27, 117, 29, .fast), (152, 27, 117, 26, .fast)
        ]
        var memory = ResponseSpeedMemory()
        memory.speed = .ultrafast
        for (width, name, effort, textWidth, expected) in samples {
            for scale: CGFloat in [0.8, 1, 1.5, 2] {
                func frame(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
                    CGRect(x: -600 + x * scale, y: 40 + (28 - height) * scale / 2, width: width * scale, height: height * scale)
                }
                let layout = SpeedButtonLayout(button: frame(0, width, 28), firstLabel: frame(name, 87, 15),
                                               lastLabel: frame(effort, textWidth, 15))
                XCTAssertEqual(layout, expected == .standard ? .plain : .inlineIcon)
                for saved in [nil, ResponseSpeed.fast, .standard, .ultrafast] {
                    XCTAssertEqual(memory.displayedSpeed(iconVisible: false, offered: [.fast], saved: saved, layout: layout), expected)
                }
            }
        }
    }

    func testUnknownOrMovingLayoutIsNotEvidenceOfASpeed() {
        let button = CGRect(x: 0, y: 0, width: 190, height: 28)
        let name = CGRect(x: 27, y: 7, width: 87, height: 15)
        let effort = CGRect(x: 118, y: 7, width: 63, height: 15)
        for (first, last) in [(name.offsetBy(dx: -10, dy: 0), effort), (name, effort.offsetBy(dx: -12, dy: 0)),
                              (name, effort.offsetBy(dx: 0, dy: 5)), (.zero, effort), (name, .zero), (effort, name)] {
            XCTAssertNil(SpeedButtonLayout(button: button, firstLabel: first, lastLabel: last))
        }
        let memory = ResponseSpeedMemory()
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: [.fast], saved: .standard, layout: .plain), .fast)
        XCTAssertEqual(memory.displayedSpeed(iconVisible: false, offered: [], saved: .standard, layout: .inlineIcon), .standard)
        XCTAssertEqual(memory.displayedSpeed(iconVisible: false, offered: [.fast, .ultrafast], saved: .ultrafast, layout: .inlineIcon), .ultrafast)
    }

    func testHiddenSolBoltDoesNotReviveRememberedUltrafast() {
        let layout = SpeedButtonLayout(button: CGRect(x: 0, y: 0, width: 162, height: 28),
                                       firstLabel: CGRect(x: 27, y: 7, width: 74, height: 15),
                                       lastLabel: CGRect(x: 104, y: 7, width: 49, height: 15))
        var memory = ResponseSpeedMemory()
        memory.speed = .ultrafast
        XCTAssertEqual(memory.displayedSpeed(iconVisible: false, offered: [.fast, .ultrafast], saved: .standard, layout: layout), .fast)
    }

    func testSavedSpeedSurvivesNewMemoryInstancesAndStaysOneSmallFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("speed.txt")
        var memory = ResponseSpeedMemory()
        for _ in 0..<100 {
            for speed in ResponseSpeed.allCases {
                memory.speed = speed
                try memory.write(to: url)
                let restored = try ResponseSpeedMemory(contentsOf: url)
                XCTAssertEqual(restored.speed, speed)
                XCTAssertEqual(restored.toggle(for: .standard).command, speed.command)
                XCTAssertLessThanOrEqual(try Data(contentsOf: url).count, 10)
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["speed.txt"])
    }

    func testMissingOrInvalidSavedSpeedDoesNotBecomeARealTier() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("speed.txt")
        XCTAssertThrowsError(try ResponseSpeedMemory(contentsOf: url))
        for value in ["", "Unknown", "Fast\nUltrafast", String(repeating: "a", count: 1_000)] {
            try Data(value.utf8).write(to: url)
            XCTAssertThrowsError(try ResponseSpeedMemory(contentsOf: url))
        }
        var memory = ResponseSpeedMemory()
        memory.recordPostedToggle(.fast)
        try memory.write(to: url)
        XCTAssertEqual(try ResponseSpeedMemory(contentsOf: url).speed, .fast)
    }

    func testStandardRepeatsTheLastPostedActiveToggle() {
        var memory = ResponseSpeedMemory()
        for tier in [ResponseSpeed.fast, .ultrafast] {
            memory.recordPostedToggle(tier)
            XCTAssertEqual(memory.toggle(for: .standard).command, tier.command)
            memory.recordPostedToggle(memory.toggle(for: .standard))
            XCTAssertEqual(memory.speed, .standard)
            XCTAssertNil(memory.toggle(for: .standard).command) // A second Standard click must not turn the tier back on.
        }
    }

    func testUnknownStandardUsesUltrafastAndAllowsAnotherClickToUndoTheGuess() {
        var memory = ResponseSpeedMemory()
        XCTAssertNil(memory.speed)
        XCTAssertEqual(memory.toggle(for: .standard).command, "/ultrafast")
        XCTAssertNil(memory.speed) // Resolving a command does not claim it was actually posted.
        memory.recordPostedToggle(memory.toggle(for: .standard))
        XCTAssertEqual(memory.toggle(for: .standard).command, "/ultrafast")
        memory.recordPostedToggle(memory.toggle(for: .standard))
        XCTAssertEqual(memory.speed, .standard)
        XCTAssertNil(memory.toggle(for: .standard).command)
    }

    func testSwitchingAndRepeatedWheelTogglesMatchCodexSemantics() {
        var memory = ResponseSpeedMemory()
        for (command, expected) in [(ResponseSpeed.fast, ResponseSpeed.fast), (.ultrafast, .ultrafast),
                                    (.ultrafast, .standard), (.fast, .fast), (.fast, .standard)] {
            memory.recordPostedToggle(command)
            XCTAssertEqual(memory.speed, expected)
        }
    }

    func testConfirmedCombinedAstraSpeedCanBeTurnedOff() {
        var memory = ResponseSpeedMemory()
        memory.speed = .ultrafast
        XCTAssertEqual(memory.toggle(for: .standard).command, "/ultrafast")
        memory.recordPostedToggle(.ultrafast)
        XCTAssertEqual(memory.speed, .standard)
    }

    func testCurrentCodexMoreUsageDescriptionStillIdentifiesFastAsOff() {
        XCTAssertEqual(SpeedCommandState.read(title: "Fast 1.5x speed, more usage", speed: .fast), .disabled)
        XCTAssertNil(SpeedCommandState.read(title: "Fast nanx speed, more usage", speed: .fast))
        XCTAssertNil(SpeedCommandState.read(title: "Fast 1.5x speed, more usage extra", speed: .fast))
    }

    func testExactSlashDescriptionsDistinguishCurrentTier() {
        XCTAssertEqual(SpeedCommandState.read(title: "Fast 1.5x speed, increased usage", speed: .fast), .disabled)
        XCTAssertEqual(SpeedCommandState.read(title: "/fast 2x speed, increased usage", speed: .fast), .disabled)
        XCTAssertEqual(SpeedCommandState.read(title: "Fast Turn off Fast and return to standard speed", speed: .fast), .enabled)
        XCTAssertEqual(SpeedCommandState.read(title: "Ultrafast The fastest available responses for latency-sensitive work", speed: .ultrafast), .disabled)
        XCTAssertEqual(SpeedCommandState.read(title: "Ultrafast Turn off Ultrafast and return to standard speed", speed: .ultrafast), .enabled)
        XCTAssertNil(SpeedCommandState.read(title: "Standard Default speed", speed: .standard))
    }

    func testOtherControlsCannotSupplyACommandState() {
        for title in ["Fast", "Speed Fast", "Fast model", "Fast nanx speed, increased usage", "Fast -1x speed, increased usage",
                      "Chat about Fast Turn off Fast and return to standard speed", "Fast Turn off Ultrafast and return to standard speed",
                      "Fast Turn off Fast and return to standard speed extra"] {
            XCTAssertNil(SpeedCommandState.read(title: title, speed: .fast), title)
        }
    }

    func testLiveUltrafastDescriptionWithFinalPeriodIsRecognized() {
        for prefix in ["Ultrafast", "/ultrafast"] {
            XCTAssertEqual(SpeedCommandState.read(
                title: "\(prefix) The fastest available responses for latency-sensitive work.",
                speed: .ultrafast), .disabled)
        }
    }

    func testUltrafastStillRequiresTheWholeCommandDescription() {
        for title in ["Ultrafast", "Ultrafast model", "Ultrafast The fastest available responses for latency-sensitive work. extra",
                      "Ultrafast The fastest available responses for latency-sensitive work..",
                      "Ultrafast Turn off Fast and return to standard speed"] {
            XCTAssertNil(SpeedCommandState.read(title: title, speed: .ultrafast), title)
        }
    }

    func testOnlyFastAndUltrafastHaveSlashCommands() {
        XCTAssertNil(ResponseSpeed.standard.command)
        XCTAssertEqual(ResponseSpeed.fast.command, "/fast")
        XCTAssertEqual(ResponseSpeed.ultrafast.command, "/ultrafast")
    }

    func testCatalogueSpeedTiersMapOnlyFasterTiers() {
        XCTAssertEqual(["fast", "ultrafast", "standard", "priority", "Fast", ""].compactMap(ResponseSpeed.init(speedTier:)),
                       [.fast, .ultrafast])
    }

    func testHiddenFastSvgUsesSavedFastWithoutGuessingFromBarMemory() {
        var memory = ResponseSpeedMemory()
        for remembered in [nil, ResponseSpeed.standard, .fast, .ultrafast] {
            memory.speed = remembered
            for offered in [[], [ResponseSpeed.fast], [.fast, .ultrafast]] {
                XCTAssertEqual(memory.displayedSpeed(iconVisible: false, offered: offered, saved: remembered), remembered == .fast ? .fast : .standard)
            }
        }
    }

    func testIconOnASingleTierModelIsThatTierWhateverTheBarRemembers() {
        var memory = ResponseSpeedMemory()
        for remembered in [nil, ResponseSpeed.standard, .fast, .ultrafast] {
            memory.speed = remembered
            XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: [.fast], saved: .ultrafast), .fast) // GPT-6.1 Terra, Luna and older models offer only Fast.
        }
    }

    func testIconOnADualTierModelUsesTheBarsLastTierOrTheUltrafastAssumption() {
        var memory = ResponseSpeedMemory()
        let both: [ResponseSpeed] = [.fast, .ultrafast]
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: both, saved: nil), .ultrafast)
        memory.speed = .fast
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: both, saved: nil), .fast)
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: [], saved: nil), .fast) // A catalogue saved before tiers were parsed.
        memory.speed = .standard
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: both, saved: nil), .ultrafast) // The bar turned a tier off but Codex shows one on.
    }

    func testCodexsSavedChoiceOutranksTheBarsMemory() {
        var memory = ResponseSpeedMemory()
        let both: [ResponseSpeed] = [.fast, .ultrafast]
        memory.speed = .fast
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: both, saved: .ultrafast), .ultrafast) // 2026-11-03: `/ultrafast` typed in Codex showed as Fast.
        memory.speed = .ultrafast
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: both, saved: .fast), .fast)
        XCTAssertEqual(memory.displayedSpeed(iconVisible: true, offered: both, saved: .standard), .ultrafast) // Another chat turned speed off; this chat's icon still shows a tier.
        XCTAssertEqual(memory.displayedSpeed(iconVisible: false, offered: both, saved: .ultrafast), .standard)
    }

    func testCodexConfigServiceTierReadsOnlyTheTopLevelKey() {
        XCTAssertEqual(ResponseSpeed(codexConfig: "model = \"gpt-6.1-sol\"\nservice_tier = \"ultrafast\"\n\n[notice]\n"), .ultrafast)
        XCTAssertEqual(ResponseSpeed(codexConfig: "service_tier = \"priority\" # Fast\n"), .fast)
        XCTAssertEqual(ResponseSpeed(codexConfig: "  service_tier='default'"), .standard)
        XCTAssertNil(ResponseSpeed(codexConfig: "model = \"gpt-6.1-sol\"\n[profiles.work]\nservice_tier = \"ultrafast\"\n"))
        XCTAssertNil(ResponseSpeed(codexConfig: "service_tier_hint = \"ultrafast\"\nservice_tier = \"flex\"\n"))
        XCTAssertNil(ResponseSpeed(codexConfig: ""))
    }

}
