// MOVED FROM Agentic Mouse, Sources/AgenticMouseApp/CodexPinNavigation.swift (build 551).
// Model Bar owns the follow-up for all manual unpins. Mouse and Wand only send
// the regular Codex shortcut. Their panel can close immediately. — GPT-6.3 Astra
import AppKit
import ApplicationServices
import OSLog

/// Ethan works upwards through Pinned. Remember the row above before
/// Codex moves the unpinned chat into another section. — GPT-6.3 Astra
struct CodexPinNavigation {
    struct Row {
        let button: AXUIElement
        let title: String
        let selected: Bool
        let list: AXUIElement
        let nodeID: String?

        init(button: AXUIElement, title: String, selected: Bool, list: AXUIElement, nodeID: String? = nil) {
            self.button = button
            self.title = title
            self.selected = selected
            self.list = list
            self.nodeID = nodeID?.isEmpty == false ? nodeID : nil
        }

        // A shifted row can get a new AX wrapper. Chromium exposes a
        // node ID in the same window. Never identify a row by title alone.
        // — GPT-6.3 Astra
        func matches(_ original: Row) -> Bool {
            guard title == original.title else { return false }
            if let id = original.nodeID { return nodeID == id }
            return button == original.button
        }
    }

    private static let log = Logger(subsystem: "com.ethansk.codex-model-bar", category: "codex-pin-navigation")
    private let window: AXUIElement
    private let source: Row
    private let originalNeighbour: Row

    private static func selection(in rows: [Row]) -> Row? {
        guard let current = rows.first(where: \.selected), !current.title.isEmpty,
              rows.filter(\.selected).count == 1,
              rows.filter({ $0.title == current.title }).count == 1 else { return nil }
        return current
    }

    /// Pinned and Recents are adjacent AXContentLists. Flattening both
    /// let the last pin lead straight into Recents. Found and fixed by
    /// GPT-6.3 Astra.
    private static func neighbour(of current: Row, in rows: [Row]) -> Row? {
        let section = rows.filter { $0.list == current.list }
        guard let index = section.firstIndex(where: \.selected),
              let target = CodexPinnedChatRoute.previousPin(index: index, count: section.count)
        else { return nil }
        let row = section[target]
        return row.title.isEmpty ? nil : row
    }

    static func plan(window: AXUIElement, rows: [Row], pinned: Bool) -> Self? {
        guard pinned, let current = selection(in: rows),
              let neighbour = neighbour(of: current, in: rows) else { return nil }
        return Self(window: window, source: current, originalNeighbour: neighbour)
    }

    static func capture(pid: pid_t) -> CodexPinNavigation? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.18
        guard let window = focusedWindow(pid),
              let rows = rows(in: window, deadline: deadline),
              let current = selection(in: rows),
              let pinned = pinState(current.button),
              let plan = plan(window: window, rows: rows, pinned: pinned),
              pinState(plan.originalNeighbour.button) == true,
              isSelected(current.button), focusedWindow(pid) == window,
              ProcessInfo.processInfo.systemUptime < deadline else {
            log.notice("Pin shortcut only: no confirmed sidebar selection or neighbour")
            return nil
        }
        return plan
    }

    func target(in rows: [Row], pinned: Bool) -> Row? {
        guard !pinned, let current = Self.selection(in: rows),
              current.title == source.title else { return nil }
        let matches = rows.filter { $0.matches(originalNeighbour) }
        guard matches.count == 1, let match = matches.first,
              !match.selected, match.list != current.list else { return nil }
        return match
    }

    /// Wait only for the follow-up. A slow sidebar never causes another
    /// toggle or a second click. Keep diagnostics free of chat titles. — GPT-6.3 Astra
    func advance(pid: pid_t, allowed: @MainActor () -> Bool) async {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.85
        while !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline {
            do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
            guard await allowed(), !Task.isCancelled, Self.focusedWindow(pid) == window else {
                Self.log.notice("Navigation cancelled: focus or mode changed")
                return
            }
            guard let rows = Self.rows(in: window, deadline: deadline),
                  let current = Self.selection(in: rows) else { continue }
            guard current.title == source.title else {
                Self.log.notice("Navigation cancelled: selection changed")
                return
            }
            guard let pinned = Self.pinState(current.button),
                  let destination = target(in: rows, pinned: pinned) else { continue }
            let pressed = await MainActor.run {
                guard !Task.isCancelled, allowed(), Self.focusedWindow(pid) == window,
                      Self.isSelected(current.button),
                      Self.value(current.button, "AXTitle") as? String == source.title,
                      let targetWindow = Self.value(destination.button, "AXWindow"), CFEqual(targetWindow, window),
                      Self.value(destination.button, "AXTitle") as? String == destination.title,
                      destination.nodeID.map({ Self.value(destination.button, "ChromeAXNodeId") as? String == $0 }) ?? true,
                      Self.value(destination.button, "AXEnabled") as? Bool == true,
                      Self.pinState(destination.button) == true,
                      ProcessInfo.processInfo.systemUptime < deadline else { return false }
                return AXUIElementPerformAction(destination.button, kAXPressAction as CFString) == .success
            }
            guard pressed else {
                Self.log.notice("Navigation skipped: pinned target unavailable")
                return
            }
            for _ in 0..<6 {
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                guard await allowed(), Self.focusedWindow(pid) == window else { break }
                if Self.isSelected(destination.button),
                   Self.value(destination.button, "AXTitle") as? String == destination.title,
                      destination.nodeID.map({ Self.value(destination.button, "ChromeAXNodeId") as? String == $0 }) ?? true,
                   Self.pinState(destination.button) == true {
                    Self.log.notice("Confirmed selected pinned neighbour")
                    return
                }
            }
            Self.log.notice("Pinned neighbour pressed, selection unconfirmed")
            return
        }
        Self.log.notice("No confirmed pin transition and pinned neighbour before timeout")
    }

    private static func focusedWindow(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.025)
        guard let window = value(app, "AXFocusedWindow"),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement)
    }

    private static func value(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, key as CFString, &result) == .success else { return nil }
        return result
    }

    // Codex's sidebar buttons expose AXSelected=false even for the open
    // thread. Treat a missing or ambiguous emphasis marker as unknown. — GPT-6.3 Astra
    private static let emphasis = "[--color-text:var(--color-text-emphasis)]"

    private static func isSelected(_ button: AXUIElement) -> Bool {
        (value(button, "AXDOMClassList") as? [String])?.contains(emphasis) == true
    }

    private static func pinState(_ button: AXUIElement) -> Bool? {
        let children = value(button, "AXChildren") as? [AXUIElement] ?? []
        let actions = children.flatMap { [$0] + (value($0, "AXChildren") as? [AXUIElement] ?? []) }
            .filter { value($0, "AXRole") as? String == "AXButton" }
            .compactMap { value($0, "AXDescription") as? String }
            .filter { $0 == "Pin chat" || $0 == "Unpin chat" }
        return actions.count == 1 ? actions[0] == "Unpin chat" : nil
    }

    /// Read the rendered navigation lists in order, skipping conversation
    /// content and the controls inside each chat. Batch IPC per node to keep
    /// the button responsive even with many pinned chats. — GPT-6.3 Astra
    private static func rows(in window: AXUIElement, deadline: TimeInterval) -> [Row]? {
        let keys = ["AXSubrole", "AXRole", "AXDOMClassList", "AXTitle", "AXChildren", "ChromeAXNodeId"] as CFArray
        var pending: [(AXUIElement, Bool, AXUIElement?)] = [(window, false, nil)]
        var rows = [Row]()
        var remaining = 1200
        while let (node, navigation, list) = pending.popLast() {
            remaining -= 1
            var values: CFArray?
            guard remaining >= 0, ProcessInfo.processInfo.systemUptime < deadline,
                  AXUIElementCopyMultipleAttributeValues(node, keys, [], &values) == .success,
                  let fields = values as? [Any], fields.count == 6 else { return nil }
            let subrole = fields[0] as? String
            if subrole == "AXLandmarkMain" { continue }
            let inNavigation = navigation || subrole == "AXLandmarkNavigation"
            let rowList = inNavigation && subrole == "AXContentList" ? node : list
            if let rowList, fields[1] as? String == "AXButton",
               let classes = fields[2] as? [String], classes.contains("sidebar-item") {
                rows.append(Row(button: node, title: fields[3] as? String ?? "",
                                selected: classes.contains(emphasis), list: rowList, nodeID: fields[5] as? String))
                continue
            }
            for child in (fields[4] as? [AXUIElement] ?? []).reversed() {
                pending.append((child, inNavigation, rowList))
            }
        }
        return rows
    }
}

extension CodexPinNavigation {
    /// Only an Unpin action inside the selected sidebar row or an actual
    /// menu item. A message or web page saying “Unpin chat” is not a control.
    static func isUnpinControl(pid: pid_t, at point: CGPoint?) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.025)
        var hit: AXUIElement?
        if let point {
            guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success else { return false }
            // Codex can return an empty placeholder on the first hit after
            // scrolling. Ask once for the actual control, never infer it from
            // screen position. Observed on macOS 27.2.1. — GPT-6.3 Astra
            if let first = hit, AX.string(first, kAXSubroleAttribute) == "AXEmptyGroup" {
                guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success else { return false }
            }
        } else {
            hit = AX.attribute(app, kAXFocusedUIElementAttribute)
        }
        guard var node = hit else { return false }
        var owner: pid_t = 0
        guard AXUIElementGetPid(node, &owner) == .success, owner == pid else { return false }
        var action = false, menuItem = false, selected = false
        for _ in 0..<16 {
            let role = AX.role(node)
            let subrole = AX.string(node, kAXSubroleAttribute)
            if subrole == "AXLandmarkMain" { return false }
            if role == "AXWebArea" { return false }
            if role == "AXMenu" && menuItem { return true }
            if !action && ["AXTextArea", "AXTextField", "AXLink"].contains(role) { return false }
            if role == "AXButton" || role == "AXMenuItem" {
                let classes: [String] = AX.attribute(node, "AXDOMClassList") ?? []
                if classes.contains("sidebar-item") {
                    guard action && classes.contains(emphasis) else { return false }
                    selected = true
                } else {
                    let label = AX.string(node, kAXDescriptionAttribute)
                    let name = label.isEmpty ? AX.title(node) : label
                    guard name == "Unpin chat" || name == "Unpin" else { return false }
                    action = true
                    menuItem = role == "AXMenuItem"
                }
            }
            if selected && subrole == "AXLandmarkNavigation" { return true }
            guard let parent = AX.parent(node) else { return false }
            node = parent
        }
        return false
    }
}
