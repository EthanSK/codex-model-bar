import ApplicationServices
import CodexModelBarCore
import Foundation

/// An explicit tier selection through Codex's native model pop-up. Reading the
/// selected Speed row does not type into the composer or run a command. — GPT-6.2 Sol
public enum CodexSpeedMenu {
    public enum Result: Equatable {
        case applied
        case alreadySelected
        case refused(String)
    }
    public enum Reading: Equatable { case selected(ResponseSpeed), refused(String) }

    /// Reads the one selected native tier without entering a submenu or pressing a Fast-mode toggle. — GPT-6.1 Sol
    public static func inspect(in window: AXUIElement, trigger: @escaping () -> AXUIElement?,
                               ownsComposer: @escaping () -> Bool, stillCurrent: @escaping () -> Bool) -> Reading {
        let menu = Menu<AXUIElement>(
            items: { items(in: window).map { $0.map { (CodexAX.title($0), $0) } } },
            press: { CodexAX.press($0) }, trigger: trigger,
            ownsComposer: ownsComposer, maySelect: { false }, stillCurrent: stillCurrent)
        return inspect(menu)
    }

    public static func select(_ speed: ResponseSpeed, in window: AXUIElement, trigger: @escaping () -> AXUIElement?,
                              readOnly: Bool, ownsComposer: @escaping () -> Bool,
                              maySelect: @escaping () -> Bool, stillCurrent: @escaping () -> Bool) -> Result {
        let menu = Menu<AXUIElement>(
            items: { items(in: window).map { $0.map { (CodexAX.title($0), $0) } } },
            press: { CodexAX.press($0) }, trigger: trigger,
            ownsComposer: ownsComposer, maySelect: maySelect, stillCurrent: stillCurrent
        )
        return run(menu, speed: speed, readOnly: readOnly)
    }

    struct Menu<Item> {
        let items: () -> [(title: String, item: Item)]?
        let press: (Item) -> Bool
        let trigger: () -> Item?
        let ownsComposer: () -> Bool
        let maySelect: () -> Bool
        let stillCurrent: () -> Bool
    }

    static func run<Item>(_ menu: Menu<Item>, speed: ResponseSpeed, readOnly: Bool) -> Result {
        withMenu(menu, unavailable: .refused("speed-menu-unavailable"), cleanupFailed: .refused("speed-menu-cleanup-unconfirmed")) {
            choose(speed, in: menu, readOnly: readOnly)
        }
    }

    static func inspect<Item>(_ menu: Menu<Item>) -> Reading {
        withMenu(menu, unavailable: .refused("speed-menu-unavailable"), cleanupFailed: .refused("speed-menu-cleanup-unconfirmed")) {
            guard let row = wait(menu, for: { selectedSpeedRow(in: menu) }) else { return .refused("speed-selection-unreadable") }
            return .selected(row.tier)
        }
    }

    /// Extraction of existing run's open/cleanup boundary, now also used for read-only baseline inspection. — GPT-6.1 Sol
    private static func withMenu<Item, Value>(_ menu: Menu<Item>, unavailable: Value, cleanupFailed: Value, operation: () -> Value) -> Value {
        guard menu.stillCurrent(), menu.ownsComposer(), menu.items()?.isEmpty == true,
              let trigger = menu.trigger(), menu.press(trigger) else { return unavailable }

        let result = operation()
        // Closing a menu we opened is allowed on expiry only while we still own
        // the same composer and no physical input has intervened. — GPT-6.2 Sol
        guard menu.ownsComposer(), let remaining = menu.items() else { return cleanupFailed }
        if !remaining.isEmpty {
            guard let trigger = menu.trigger(), menu.press(trigger),
                  wait(menu, allowsExpiry: true, for: { menu.items()?.isEmpty == true ? true : nil }) == true
            else { return cleanupFailed }
        }
        return result
    }

    /// Reads one unambiguous native selection; only a Speed row can open a submenu. — GPT-6.1 Sol
    private static func selectedSpeedRow<Item>(in menu: Menu<Item>) -> (tier: ResponseSpeed, submenuTrigger: Item?)? {
        guard let entries = menu.items() else { return nil }
        let tiers: [(tier: ResponseSpeed, submenuTrigger: Item?)] = entries.compactMap { entry in
            if let tier = ResponseSpeed.allCases.first(where: { entry.title == "Speed " + $0.rawValue }) {
                return (tier, entry.item)
            }
            // Codex's two-choice surface names the next action, not the selected
            // tier. Reading it must never press the toggle as a submenu trigger.
            // Found and fixed by GPT-6.1 Sol.
            switch entry.title {
            case "Enable fast mode": return (.standard, nil)
            case "Enable standard mode": return (.fast, nil)
            default: return nil
            }
        }
        return tiers.count == 1 ? tiers.first : nil
    }

    private static func choose<Item>(_ speed: ResponseSpeed, in menu: Menu<Item>, readOnly: Bool) -> Result {
        guard let row = wait(menu, for: { selectedSpeedRow(in: menu) }) else { return .refused("speed-selection-unreadable") }
        if row.tier == speed { return .alreadySelected }
        let requested = speed.rawValue.lowercased()
        if readOnly { return .refused("\(requested)-not-selected") }
        guard let submenuTrigger = row.submenuTrigger,
              menu.stillCurrent(), menu.ownsComposer(), menu.press(submenuTrigger),
              let option = wait(menu, for: { () -> Item? in
            let matches = menu.items()?.filter { $0.title == speed.rawValue || $0.title.hasPrefix(speed.rawValue + " ") }
            return matches?.count == 1 ? matches?.first?.item : nil
        }), menu.maySelect(), menu.stillCurrent(), menu.ownsComposer(), menu.press(option) else {
            return .refused("\(requested)-selection-refused")
        }

        var reopened = false
        let confirmed: Bool? = wait(menu) {
            if selectedSpeedRow(in: menu)?.tier == speed { return true }
            if !reopened, menu.items()?.isEmpty == true, let trigger = menu.trigger() {
                reopened = true
                _ = menu.press(trigger)
            }
            return nil
        }
        return confirmed == true ? .applied : .refused("\(requested)-selection-unconfirmed")
    }

    private static func wait<Item, Value>(_ menu: Menu<Item>, allowsExpiry: Bool = false,
                                          for read: () -> Value?) -> Value? {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        repeat {
            guard (allowsExpiry || menu.stillCurrent()), menu.ownsComposer() else { return nil }
            if let value = read() { return value }
            Thread.sleep(forTimeInterval: 0.04)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return nil
    }

    private static func items(in window: AXUIElement) -> [AXUIElement]? {
        let ax = CodexAX.self
        var stack = [window], result: [AXUIElement] = [], visited = 0
        while let node = stack.popLast() {
            visited += 1
            guard visited <= 3_000 else { return nil }
            let role = ax.role(node)
            if role == kAXMenuItemRole as String {
                if !ax.title(node).isEmpty { result.append(node) }
                continue
            }
            if [kAXListRole, kAXOutlineRole, kAXStaticTextRole, kAXImageRole, kAXButtonRole, kAXPopUpButtonRole,
                kAXTextAreaRole].contains(role)
                || ["AXLandmarkNavigation", "AXLandmarkComplementary"].contains(ax.string(node, kAXSubroleAttribute)) {
                continue
            }
            stack.append(contentsOf: ax.children(node))
        }
        return result
    }
}
