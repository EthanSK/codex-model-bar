/*
 ============================================================================
 **MOVED FROM — MOVE HISTORY**
 2026-12-07: AgentFlow/scripts/codex-click-inspector/pane_model.py
 (measured_marker, input_focus_plan, highlight classification) and inspector.py
 (the existing 300 ms / 3 s delays). Swift port for Model Bar ownership;
 the proof rules and delays are retained, while the app lifecycle is new.
 Task: 01a250e2-0e71-7581-9664-340fb0c2b7e3. — GPT-6.1 Sol
 ============================================================================
 */
import Foundation

/// Structural click proof and the existing Agent Flow selection timing, moved from
/// Agent Flow's codex-click-inspector/pane_model.py and inspector.py (2026-12-07).
/// This never chooses a paste recipient; it describes when a measured pane may focus its own input. — GPT-6.1 Sol
public enum PaneClickFocus {
    /// Flow's existing start/stop signals, with a stop generation carried through asynchronous AX work so stale highlights cannot redirect the final Return. — GPT-6.1 Sol
    public struct FlowActivity {
        public enum Event { case recordingStarted, recordingStopped, typingStarted, typingStopped }
        public private(set) var recording = false
        public private(set) var typing = false
        public private(set) var epoch: UInt = 0
        public private(set) var stopRevision: UInt = 0
        public private(set) var startRevision: UInt = 0
        public var isActive: Bool { recording || typing }

        public init() {}

        public mutating func receive(_ event: Event) {
            switch event {
            case .recordingStarted: recording = true; startRevision &+= 1
            case .typingStarted: typing = true; startRevision &+= 1
            case .recordingStopped: recording = false; stopRevision &+= 1
            case .typingStopped: typing = false; stopRevision &+= 1
            }
            epoch &+= 1
        }

        public mutating func reset() {
            recording = false; typing = false; epoch &+= 1; stopRevision &+= 1; startRevision &+= 1
        }

        public func permitsHighlight(capturedStopRevision: UInt?) -> Bool {
            capturedStopRevision == nil || capturedStopRevision == stopRevision // No baseline exists until initial AX sampling finishes, exactly where the old helper captured its epoch.
        }
    }

    /// The old helper's silent-listener check (mouse_monitor.py 60–92), moved with its tests: macOS counted a hardware left press, yet no tap callback arrived by the next health tick. — Claude Opus 5.5
    public struct ClickHealth {
        private var lastSystemCount: UInt32?
        private var received = 0, lastReceived = 0
        private var awaitingCallback = false

        public init() {}

        public mutating func receivedMouseDown() { received += 1 }

        /// Starts fresh evidence when the tap is (re-)enabled; presses missed before then cannot diagnose the new connection.
        public mutating func restart(systemCount: UInt32) {
            lastSystemCount = systemCount
            lastReceived = received
            awaitingCallback = false
        }

        /// A closed tap has no evidence until it is enabled again.
        public mutating func forget() {
            lastSystemCount = nil
            awaitingCallback = false
        }

        /// One health tick. A suspected stall is confirmed only on the next tick, so an already-queued callback can still arrive; a counter reset is never a stall.
        public mutating func isStalled(systemCount: UInt32) -> Bool {
            guard let last = lastSystemCount else { return false }
            let callbacksArrived = received != lastReceived
            let stalled = awaitingCallback && !callbacksArrived && systemCount >= last
            awaitingCallback = systemCount > last && !callbacksArrived
            lastSystemCount = systemCount
            lastReceived = received
            return stalled
        }
    }

    public struct Node {
        public var role: String
        public var subrole: String
        public var identifier: String
        public var domIdentifier: String
        public var frame: CGRect?
        public var isConversation: Bool
        public var isMainContent: Bool
        public var isEditable: Bool?
        public var isFocused: Bool?

        public init(role: String, subrole: String = "", identifier: String = "", domIdentifier: String = "",
                    frame: CGRect? = nil, isConversation: Bool = false, isMainContent: Bool = false,
                    isEditable: Bool? = nil, isFocused: Bool? = nil) {
            self.role = role; self.subrole = subrole; self.identifier = identifier
            self.domIdentifier = domIdentifier; self.frame = frame
            self.isConversation = isConversation; self.isMainContent = isMainContent; self.isEditable = isEditable
            self.isFocused = isFocused
        }
    }

    public struct Path {
        public var nodes: [Node]
        public var window: UInt
        public var windowFrame: CGRect
        public var isStable: Bool

        public init(nodes: [Node], window: UInt, windowFrame: CGRect, isStable: Bool = true) {
            self.nodes = nodes; self.window = window; self.windowFrame = windowFrame; self.isStable = isStable
        }

        public var pane: String? {
            Self.pane(in: nodes)
        }

        /// Share the measured markers with the read-only paste outline. — GPT-6.3 Astra
        public static func pane(in ancestry: some Sequence<Node>) -> String? {
            var sawConversation = false
            for node in ancestry {
                sawConversation = sawConversation || node.isConversation
                guard sawConversation else { continue }
                if node.role == "AXGroup", node.isMainContent { return "main" }
                for identifier in [node.identifier, node.domIdentifier] {
                    if (node.role == "AXTabPanel" || node.subrole == "AXTabPanel"),
                       identifier.range(of: "^app-shell-tab-panel-app-shell-tab:[0-9]+$", options: .regularExpression) != nil {
                        return "side"
                    }
                    if node.role == "AXGroup", identifier.hasSuffix("-chat-panel") { return "main" }
                }
                if node.subrole == "AXLandmarkMain" { return "main" }
            }
            return nil
        }

        /// A neutral container without a Conversation can be a transient native hit, even at an old renderer size. Re-read it; this alone never proves a pane or permits focusing. Found by Claude Fable 5.2. Fixed by GPT-6.1 Sol. — GPT-6.1 Sol
        public var needsHitRetest: Bool {
            guard let leaf = nodes.first else { return false }
            return ["AXGroup", "AXWindow", "AXWebArea", "AXScrollArea"].contains(leaf.role)
                && !nodes.contains { $0.isConversation || controlRoles.contains($0.role) }
        }

        public var isCoarseHit: Bool {
            needsHitRetest && nodes.first?.frame == windowFrame
        }

        /// Re-find the same measured pane after the capture allowance; Chromium may replace its wrapper while the user highlights. Found and fixed by GPT-6.1 Sol. — GPT-6.1 Sol
        public func conversationIndex(matching plan: Plan, window expectedWindow: UInt) -> Int? {
            guard window == expectedWindow, pane == nil || pane == plan.pane else { return nil } // A partial fresh ancestry may omit the outer marker; the click already proved this exact Conversation/frame. Contradictory markers still reject. Found and fixed by GPT-6.1 Sol.
            return nodes.firstIndex { $0.isConversation && $0.frame == plan.frame }
        }
    }

    public struct Plan {
        public let pane: String
        public let frame: CGRect
        public let usesFocusedConversation: Bool
    }

    /// At Agent Flow finish there is no click to borrow. Only the whole chat
    /// itself can identify its pane. An outline estimate carries no authority.
    public static func finishPlan(focus: Path) -> Plan? {
        guard focus.isStable, focus.window != 0, let leaf = focus.nodes.first,
              leaf.isConversation, leaf.role == "AXGroup", leaf.isFocused == true, leaf.isEditable == false,
              let pane = focus.pane, let frame = leaf.frame, isInside(frame, outer: focus.windowFrame) else { return nil }
        return Plan(pane: pane, frame: frame, usesFocusedConversation: true)
    }

    /// Buttons, links, drafts and unknown windows keep their own focus. Neither last-clicked pane nor learned rectangles count as proof. — GPT-6.1 Sol
    public static func plan(click: Path, focus: Path, point: CGPoint, highlight: Bool = false) -> Plan? {
        guard click.isStable, focus.isStable, click.window != 0, click.window == focus.window,
              click.windowFrame == focus.windowFrame, let leaf = focus.nodes.first else { return nil }
        var pane = click.pane
        if highlight, pane == nil, click.nodes.first?.role == "AXStaticText",
           leaf.isFocused == true, leaf.isEditable == false, leaf.isConversation,
           let measured = click.nodes.first(where: \.isConversation)?.frame, leaf.frame == measured {
            // A partial text hit may lose the outer tab marker. Require the same
            // measured Conversation on both paths. Found and fixed by GPT-6.3 Astra.
            pane = focus.pane
        }
        if let pane,
           let index = click.nodes.firstIndex(where: \.isConversation), let frame = click.nodes[index].frame,
           isInside(frame, outer: focus.windowFrame), frame.contains(point),
           !(pane == focus.pane && leaf.isFocused == true && leaf.isEditable == true && leaf.frame?.contains(point) == true),
           !click.nodes[..<index].contains(where: { controlRoles.contains($0.role) }) {
            return Plan(pane: pane, frame: frame, usesFocusedConversation: false)
        }
        // Chromium's coarse cache may borrow only the freshly focused Conversation containing this exact click, never an old composer.
        if click.isCoarseHit, leaf.isFocused == true, leaf.isEditable == false, leaf.isConversation,
           let pane = focus.pane, let frame = leaf.frame, isInside(frame, outer: focus.windowFrame), frame.contains(point) {
            return Plan(pane: pane, frame: frame, usesFocusedConversation: true)
        }
        return nil
    }

    public static func isHighlight(clickCount: Int, dragPoints: CGFloat) -> Bool {
        clickCount > 1 || dragPoints > 4
    }

    /// The helper's measured rectangles allow one point of native rounding, while still rejecting empty or genuinely out-of-window regions. — GPT-6.1 Sol
    public static func isInside(_ frame: CGRect, outer: CGRect) -> Bool {
        frame.size.width > 0 && frame.size.height > 0
            && frame.minX >= outer.minX - 1 && frame.minY >= outer.minY - 1
            && frame.maxX <= outer.maxX + 1 && frame.maxY <= outer.maxY + 1 // Exact Rect.inside contract from pane_model.py28–32; CGRect.contains lost the original one-point allowance during migration.
    }

    /// “Half the wait” covers both Ask in side chat and the longer idle window for
    /// starting dictation. Preserve the previous pair as an explicit choice. — GPT-6.3 Astra
    public enum SelectionReturn: String, CaseIterable {
        case oneSecond, twoSeconds, keepSelected
        public static let initial = SelectionReturn.oneSecond

        public var delay: TimeInterval? {
            switch self {
            case .oneSecond: return 1
            case .twoSeconds: return 2
            case .keepSelected: return nil
            }
        }

        public var idleDelay: TimeInterval? { delay.map { $0 * 1.5 } }
    }

    public static let captureOnStartDelay: TimeInterval = 0.3

    /// nil leaves a highlighted message alone. Ordinary clicks still ready the clicked pane. — GPT-6.3 Astra
    public static func highlightDelay(clickCount: Int, dragPoints: CGFloat, hasActiveFlow: Bool,
                                      selection: SelectionReturn = .initial) -> TimeInterval? {
        guard isHighlight(clickCount: clickCount, dragPoints: dragPoints) else { return 0 }
        return hasActiveFlow ? selection.delay : selection.idleDelay
    }

    private static let controlRoles: Set<String> = ["AXButton", "AXLink", "AXTextArea", "AXTextField", "AXComboBox",
                                                   "AXMenuItem", "AXCheckBox", "AXSlider", "AXPopUpButton"]
}
