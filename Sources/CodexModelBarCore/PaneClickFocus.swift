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
        public var isActive: Bool { recording || typing }

        public init() {}

        public mutating func receive(_ event: Event) {
            switch event {
            case .recordingStarted: recording = true
            case .typingStarted: typing = true
            case .recordingStopped: recording = false; stopRevision &+= 1
            case .typingStopped: typing = false; stopRevision &+= 1
            }
            epoch &+= 1
        }

        public mutating func reset() {
            recording = false; typing = false; epoch &+= 1; stopRevision &+= 1
        }

        public func permitsHighlight(capturedStopRevision: UInt?) -> Bool {
            capturedStopRevision == nil || capturedStopRevision == stopRevision // No baseline exists until initial AX sampling finishes, exactly where the old helper captured its epoch.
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

        public init(role: String, subrole: String = "", identifier: String = "", domIdentifier: String = "",
                    frame: CGRect? = nil, isConversation: Bool = false, isMainContent: Bool = false,
                    isEditable: Bool? = nil) {
            self.role = role; self.subrole = subrole; self.identifier = identifier
            self.domIdentifier = domIdentifier; self.frame = frame
            self.isConversation = isConversation; self.isMainContent = isMainContent; self.isEditable = isEditable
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
            var sawConversation = false
            for node in nodes {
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

        public var isCoarseHit: Bool {
            guard let leaf = nodes.first else { return false }
            return ["AXGroup", "AXWindow", "AXWebArea", "AXScrollArea"].contains(leaf.role)
                && leaf.frame == windowFrame && !nodes.contains { $0.isConversation || controlRoles.contains($0.role) }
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

    /// Buttons, links, drafts and unknown windows keep their own focus. Neither last-clicked pane nor learned rectangles count as proof. — GPT-6.1 Sol
    public static func plan(click: Path, focus: Path, point: CGPoint) -> Plan? {
        guard click.isStable, focus.isStable, click.window != 0, click.window == focus.window,
              click.windowFrame == focus.windowFrame, let leaf = focus.nodes.first else { return nil }
        if let pane = click.pane,
           let index = click.nodes.firstIndex(where: \.isConversation), let frame = click.nodes[index].frame,
           focus.windowFrame.contains(frame), frame.contains(point),
           !(pane == focus.pane && leaf.isEditable == true && leaf.frame?.contains(point) == true),
           !click.nodes[..<index].contains(where: { controlRoles.contains($0.role) }) {
            return Plan(pane: pane, frame: frame, usesFocusedConversation: false)
        }
        // Chromium's coarse cache may borrow only the freshly focused Conversation containing this exact click, never an old composer.
        if click.isCoarseHit, leaf.isEditable == false, leaf.isConversation,
           let pane = focus.pane, let frame = leaf.frame, focus.windowFrame.contains(frame), frame.contains(point) {
            return Plan(pane: pane, frame: frame, usesFocusedConversation: true)
        }
        return nil
    }

    public static func isHighlight(clickCount: Int, dragPoints: CGFloat) -> Bool {
        clickCount > 1 || dragPoints > 4
    }

    /// Preserve Ethan's tuned waits: 300 ms during Flow, 3 seconds before an idle highlight is cleared. Modifiers alone never add a wait. — GPT-6.1 Sol
    public static func highlightDelay(clickCount: Int, dragPoints: CGFloat, hasActiveFlow: Bool) -> TimeInterval {
        isHighlight(clickCount: clickCount, dragPoints: dragPoints) ? (hasActiveFlow ? 0.3 : 3) : 0
    }

    private static let controlRoles: Set<String> = ["AXButton", "AXLink", "AXTextArea", "AXTextField", "AXComboBox",
                                                   "AXMenuItem", "AXCheckBox", "AXSlider", "AXPopUpButton"]
}
