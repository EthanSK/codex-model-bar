import AppKit
import ApplicationServices
import QuartzCore
import CodexModelBarCore
import CodexNativeControls

/// Draws a coloured outline around the expected normal paste destination, including when only the whole chat has focus. — GPT-6.3 Astra
///
/// It reads focus only: it never moves focus, reads draft text or changes a macOS setting. — Claude Opus 5.5; GPT-6.1 Sol
final class ComposerOutline: NSObject {
    private(set) var style: ComposerOutlineStyle
    private let defaults: UserDefaults
    private var panel: ComposerOutlinePanel?
    private var composerBounds: CGRect? // The outlined composer box in top-left screen coordinates, as Accessibility and the tracker report them; nil while hidden.
    private var snapshot = CodexWindowTracker.Snapshot(codexPID: nil, windowFrame: nil, codexIsFrontmost: false)
    private var trackedInput: AXUIElement? // Only a verified focused composer may reach keyboard actions.
    private var history = PasteHistory<AXUIElement>()
    private var drawnInput: AXUIElement?
    private var drawnSource: PasteSource?
    private var trackedKeyboardOwnerPID: pid_t? // Logs a keyboard handoff once, rather than on every geometry read.
    private var timer: Timer?
    private let reads = OutlineReads<FocusRead>()
    private var lastReadMiss: String?

    private enum FocusRead {
        case found(input: AXUIElement, composerBounds: CGRect, keyboardOwnerPID: pid_t?, source: PasteSource)
        case missing(String)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = Preferences.composerOutline(in: defaults)
    }

    deinit { timer?.invalidate() }

    /// Follows the window tracker. Hides at once when Codex stops being the frontmost app, and reads focus again when it returns. — Claude Opus 5.5
    func update(for snapshot: CodexWindowTracker.Snapshot) {
        history.update(pid: style.isShown ? snapshot.codexPID : nil,
                       visible: snapshot.codexIsFrontmost ? snapshot.taskWindows.map(\.id) : [])
        let windowChanged = self.snapshot.focusedWindowID != snapshot.focusedWindowID
        if windowChanged {
            reads.invalidate()
            trackedInput = nil
            hide(reason: "focused-window-changed")
        }
        self.snapshot = snapshot
        guard style.isShown, snapshot.codexIsFrontmost, snapshot.codexPID != nil else { // Codex must stay frontmost; its actual focused input also remains outlined while Agent Flow's non-activating typing panel holds the keyboard. Ethan rejected system-wide Full Keyboard Access because its ring appeared over other apps; do not reintroduce it (2026-12-07, Codex chat 01a250e2-0e71-7581-9664-340fb0c2b7e3).
            stopWatching(reason: style.isShown ? "codex-not-frontmost" : "turned-off")
            return
        }
        if let composerBounds, !snapshot.canOutline(composerBounds) { hide(reason: "window-covered-or-unavailable") }
        if timer != nil && (windowChanged || composerBounds != nil) { refresh(focusChanged: windowChanged) } // Immediately check the new window or follow the old one during a drag.
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.refresh() } // Composer growth while typing sends no focus notification. Runs only while Codex is frontmost, like the model watcher's poll.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh(focusChanged: true)
    }

    /// Reads Codex's own focused composer. Its focus notifications move the outline as soon as focus does. — Claude Opus 5.5; GPT-6.1 Sol
    func refresh(focusChanged: Bool = false) {
        guard style.isShown, snapshot.codexIsFrontmost, let pid = snapshot.codexPID, AX.isTrusted else { return }
        let trackedInput = self.trackedInput
        let lastFocused = history.input(in: snapshot.focusedWindowID)
        reads.request(focusChanged: focusChanged, read: {
            Self.focusedComposer(pid: pid, trackedInput: trackedInput, lastFocused: lastFocused)
        }) { [weak self] read in
            guard let self, self.style.isShown, self.snapshot.codexIsFrontmost, self.snapshot.codexPID == pid else { return }
            // Recheck just before drawing. The tracker may not have seen an
            // app switch yet. Found by GPT-6.1 Sol. Fixed by Claude Opus 5.5.
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                if case .found = read { Log.info("composer-outline dropped-read reason=codex-left-during-read") }
                self.hide(reason: "codex-left-during-read")
                return
            }
            switch read {
            case let .found(input, bounds, owner, source):
                let previousInput = self.drawnInput
                self.trackedInput = source == .focused ? input : nil
                self.lastReadMiss = nil
                if self.snapshot.canOutline(bounds) {
                    self.history.observe(input, source: source, in: self.snapshot.focusedWindowID)
                    if self.trackedKeyboardOwnerPID != owner || self.drawnSource != source || previousInput.map({ CFEqual($0, input) }) != true {
                        Log.selection?.record("outline=\(source.rawValue) input-hash=\(CFHash(input))")
                        Log.info("composer-outline target keyboard-owner=\(owner.map(String.init) ?? "unknown-native-input-focus") codex-pid=\(pid) input-hash=\(CFHash(input)) frame=\(bounds) source=\(source.rawValue)") // Only ownership or input changes are logged; no draft text is read. An absent native property is not a fabricated Codex keyboard-owner claim.
                    }
                    self.drawnInput = input
                    self.drawnSource = source
                    self.trackedKeyboardOwnerPID = owner
                    self.show(around: bounds, sameInput: previousInput.map { CFEqual($0, input) } == true)
                } else {
                    self.hide(reason: "window-covered-or-unavailable")
                }
            case let .missing(reason):
                self.trackedInput = nil
                if self.lastReadMiss != reason {
                    self.lastReadMiss = reason
                    Log.info("composer-outline unavailable cause=\(reason)") // Log a changed miss even before the first panel exists; no repeated 5 Hz messages or chat/draft text. Found by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
                }
                self.hide(reason: "no-focused-composer")
            }
        }
    }

    /// A change of focus can land while a 200 ms poll is waiting behind a long
    /// transcript scan. Let the scan yield to the new read just as it would to
    /// a click. A timer tick never interrupts discovery. Only the latest focus
    /// may draw, hide or teach paste history. Found and fixed by GPT-6.3 Astra.
    final class OutlineReads<Result> {
        private var revision = 0
        private var polling = false
        private var followingFocus = false
        private var latest: (() -> Void)?

        func request(focusChanged: Bool, read: @escaping () -> Result, deliver: @escaping (Result) -> Void) {
            if focusChanged {
                revision &+= 1
                if followingFocus {
                    latest = { [weak self] in self?.request(focusChanged: true, read: read, deliver: deliver) }
                    return
                }
                followingFocus = true
            } else {
                guard !polling, !followingFocus else { return }
                polling = true
            }
            let ticket = revision
            let work = { [weak self] in
                let result = AX.hasQueuedAction ? nil : read()
                DispatchQueue.main.async {
                    guard let self else { return }
                    if focusChanged {
                        self.followingFocus = false
                        let again = self.latest
                        self.latest = nil
                        again?()
                    } else {
                        self.polling = false
                    }
                    guard self.revision == ticket else { return }
                    if let result { deliver(result) }
                    else if focusChanged {
                        // A waiting control wins. Keep one ordinary read behind
                        // it without replaying input. Found and fixed by GPT-6.3 Astra.
                        self.request(focusChanged: false, read: read, deliver: deliver)
                    }
                }
            }
            if focusChanged { AX.enqueueAction(work) }
            else { AX.queue.async { work() } }
        }

        func invalidate() {
            revision &+= 1
            latest = nil
        }
    }

    /// The "Composer outline" submenu for the toolbar's right-click menu. — Claude Opus 5.5
    func menuItem() -> NSMenuItem {
        let menu = NSMenu()
        menu.addItem(item(SettingsRow.outline.title, action: #selector(toggleShown), isOn: style.isShown))
        menu.addItem(.separator())
        for color in ComposerOutlineStyle.Color.allCases {
            menu.addItem(item(color.title, action: #selector(chooseColor(_:)), isOn: style.color == color, value: color.rawValue))
        }
        menu.addItem(.separator())
        for thickness in ComposerOutlineStyle.Thickness.allCases {
            menu.addItem(item(thickness.title, action: #selector(chooseThickness(_:)), isOn: style.thickness == thickness, value: thickness.rawValue))
        }
        menu.addItem(.separator())
        menu.addItem(item(SettingsRow.glow.title, action: #selector(toggleGlow), isOn: style.glows))
        let parent = NSMenuItem(title: SettingsPage.Group.outline.title, action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }

    // MARK: - Showing and hiding

    private func show(around composer: CGRect, sameInput: Bool = false) {
        let wasHidden = panel == nil
        let panel = self.panel ?? ComposerOutlinePanel(style: style)
        self.panel = panel
        let animate = Self.animatesHeight(from: composerBounds, to: composer, sameInput: sameInput,
                                          reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, style: style)
        composerBounds = composer
        panel.outlineView.style = style
        panel.outlineView.isPreview = drawnSource != .focused
        let frame = CodexWindowTracker.cocoa(style.panelFrame(aroundComposer: composer))
        panel.follow(frame, animateHeight: animate)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if wasHidden {
            Log.info("composer-outline shown")
            Log.selection?.record("outline=shown")
        }
    }

    private func hide(reason: String) {
        drawnInput = nil
        drawnSource = nil
        trackedKeyboardOwnerPID = nil
        guard let panel else { return }
        self.panel = nil
        composerBounds = nil
        panel.close() // Released like a hidden toolbar panel, which would otherwise stay registered on every Space.
        Log.info("composer-outline hidden reason=\(reason)")
        Log.selection?.record("outline=hidden reason=\(reason)")
    }

    private func stopWatching(reason: String) {
        reads.invalidate()
        timer?.invalidate()
        timer = nil
        trackedInput = nil
        lastReadMiss = nil
        hide(reason: reason)
    }

    /// Ease only growth of the same bottom-anchored input; first appearance, pane changes and window movement remain immediate. — GPT-6.1 Sol
    static func animatesHeight(from previous: CGRect?, to current: CGRect, sameInput: Bool, reduceMotion: Bool, style: ComposerOutlineStyle) -> Bool {
        guard let previous, sameInput, !reduceMotion else { return false }
        return previous.minX == current.minX && previous.width == current.width
            && previous.maxY == current.maxY && previous.height != current.height
            && style.supportsHeightAnimation(aroundComposer: previous) && style.supportsHeightAnimation(aroundComposer: current)
    }

    // MARK: - Menu actions

    @objc private func toggleShown() { change { $0.isShown.toggle() } }
    @objc private func toggleGlow() { change { $0.glows.toggle() } }

    @objc private func chooseColor(_ sender: NSMenuItem) {
        guard let color = (sender.representedObject as? String).flatMap(ComposerOutlineStyle.Color.init(rawValue:)) else { return }
        change { $0.color = color }
    }

    @objc private func chooseThickness(_ sender: NSMenuItem) {
        guard let thickness = (sender.representedObject as? String).flatMap(ComposerOutlineStyle.Thickness.init(rawValue:)) else { return }
        change { $0.thickness = thickness }
    }

    /// Settings and the right-click menu use this same preference write and redraw path. — GPT-6.1 Sol
    func change(_ edit: (inout ComposerOutlineStyle) -> Void) {
        edit(&style)
        Preferences.saveComposerOutline(style, in: defaults)
        update(for: snapshot) // Starts or stops watching when Show changes.
        if let composerBounds { show(around: composerBounds) } // Redraw now; thickness also changes the panel's size.
    }

    private func item(_ title: String, action: Selector, isOn: Bool, value: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        item.representedObject = value
        return item
    }

    // MARK: - Accessibility read

    /// Codex must remain frontmost. A known other keyboard owner rejects; a missing owner requires fresh input-focus proof below. Agent Flow's nonactivating typing panel remains allowed. — GPT-6.1 Sol
    static func hasOutlineKeyboardContext(codexPID: pid_t, frontmostPID: pid_t?, keyboardOwnerPID: pid_t?, agentFlowPIDs: Set<pid_t>) -> Bool {
        guard frontmostPID == codexPID else { return false }
        guard let keyboardOwnerPID else { return true } // First-open Codex omits the focused-element properties even while its exact composer reports AXFocused=true (native75/77/78); the broader focused-application attempt did not fix78. Positive input proof, not a guessed previous pane, may drive this display. Actions stay strict.
        return keyboardOwnerPID == codexPID || agentFlowPIDs.contains(keyboardOwnerPID)
    }

    /// Codex's actual focused composer and its visible box, including its keyboard handoff to Agent Flow. Call on `AX.queue`. — Claude Opus 5.5; GPT-6.1 Sol
    private static func focusedComposer(pid: pid_t, trackedInput: AXUIElement?, lastFocused: AXUIElement?) -> FocusRead {
        let keyboardOwnerPID = AX.keyboardOwnerPID()
        let agentFlowPIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID).map(\.processIdentifier))
        guard hasOutlineKeyboardContext(codexPID: pid, frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                        keyboardOwnerPID: keyboardOwnerPID, agentFlowPIDs: agentFlowPIDs) else { return .missing("keyboard-context owner=\(keyboardOwnerPID.map(String.init) ?? "unknown")") }
        var focusedValue: CFTypeRef?
        let focusError = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString, &focusedValue)
        let focused = focusedValue.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        let input: AXUIElement?
        var hasContainerProof = false
        if let trackedInput, let focused, CFEqual(trackedInput, focused) {
            input = trackedInput // Already identified as a composer when first outlined.
        } else if focused == nil, let trackedInput, AX.isFocused(trackedInput),
                  let window = AX.focusedWindow(pid: pid),
                  let inputWindow: AXUIElement = AX.attribute(trackedInput, kAXWindowAttribute), CFEqual(window, inputWindow) {
            input = trackedInput // The same proven input still has native focus in the current window. Avoid repeating its ancestor walk every200ms merely because Chromium keeps omitting the app-level property.
        } else {
            if let focused, AX.role(focused) == kAXTextAreaRole as String {
                hasContainerProof = hasComposerBody(focused)
            }
            input = AX.focusedWindow(pid: pid).flatMap {
                if focused == nil {
                    guard let candidate = CodexUI.pairedComposer(in: $0) ?? CodexUI.unpairedFocusedComposer(in: $0),
                          hasComposerBody(candidate) else { return nil }
                    hasContainerProof = true
                    return CodexComposerFocus.focusedInput(in: $0, containerProvenComposer: candidate) // A completed scan and fresh AXFocused/window path identify the real first-open input without focusing it or waiting for model controls.
                }
                if hasContainerProof, let focused,
                   let input = CodexComposerFocus.focusedInput(in: $0, containerProvenComposer: focused) { return input } // The measured component identifies a first-open input before its model button mounts. Reciprocal window/embedded-page and internal-focus checks remain. Model-control delay found by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
                return CodexComposerFocus.focusedInput(in: $0, previousComposer: trackedInput) ?? CodexUI.pairedComposer(in: $0) // The paired candidate also covers group/page focus; the action resolver keeps its original API and strict behaviour.
            }
        }
        // The blue box around a whole Conversation can select the side pane for
        // model controls while unfocused paste still goes to main. Do not feed
        // that pane choice back into the outline. Found and fixed by GPT-6.3 Astra.
        if let focused, keyboardOwnerPID != nil, CodexComposerFocus.isFocusContainer(AX.role(focused)),
           let window = AX.focusedWindow(pid: pid),
           let destination = preview(in: window, focused: focused, lastFocused: lastFocused),
           let stillFocused: AXUIElement = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute),
           CFEqual(stillFocused, focused), let current = AX.focusedWindow(pid: pid), CFEqual(current, window) {
            return geometry(destination.input, owner: keyboardOwnerPID, source: destination.source)
        }
        guard let input else { return .missing("no-input app-focus-error=\(focusError.rawValue) role=\(focused.map(AX.role) ?? "none") container-proof=\(hasContainerProof)") }
        let currentFocused: AXUIElement? = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        let flaggedWithoutAppElement = focused == nil && currentFocused == nil && AX.isFocused(input)
        guard (CodexComposerFocus.hasInternalFocus(input, pid: pid) || flaggedWithoutAppElement),
              keyboardOwnerPID != nil || AX.isFocused(input) else { // Display only: unknown system focus needs the input's positive native focus flag. Keep showing this actual Codex destination while Codex is frontmost; never infer a pane or loosen actions' `hasFocus`. A nonactivating companion with an unreadable keyboard owner can also leave this ring visible. Ethan's Codex-only/AgentFlow requirements, chat01a250e2-0e71-7581-9664-340fb0c2b7e3.
            return .missing("not-internal-focus app-focus-error=\(focusError.rawValue) role=\(focused.map(AX.role) ?? "none") input-focused=\(AX.isFocused(input))")
        }
        return geometry(input, owner: keyboardOwnerPID, source: .focused)
    }

    private static func geometry(_ input: AXUIElement, owner: pid_t?, source: PasteSource) -> FocusRead {
        guard let inputBounds = CodexWindowTracker.axFrame(input) else { return .missing("input-frame-unavailable") }
        let container = outlineContainer(of: input)
        let bounds = visibleComposerBounds(inputBounds: inputBounds, parentBounds: container.flatMap { CodexWindowTracker.axFrame($0.element) },
                                           parentClasses: container?.classes ?? [])
        return .found(input: input, composerBounds: bounds, keyboardOwnerPID: owner, source: source)
    }

    enum PasteSource: String { case focused, remembered, primary, sole }

    /// Only observed focus teaches the outline. Never remember a prediction
    /// as an actual click or carry it across windows or relaunches. — GPT-6.3 Astra
    struct PasteHistory<Input> {
        private var pid: pid_t?
        private var inputs: [CGWindowID: Input] = [:]

        mutating func update(pid: pid_t?, visible: [CGWindowID]) {
            if self.pid != pid || pid == nil { inputs.removeAll() }
            self.pid = pid
            if !visible.isEmpty { inputs = inputs.filter { visible.contains($0.key) } }
        }

        mutating func observe(_ input: Input, source: PasteSource, in window: CGWindowID?) {
            guard pid != nil, source == .focused, let window else { return }
            inputs[window] = input
        }

        func input(in window: CGWindowID?) -> Input? { window.flatMap { inputs[$0] } }
    }

    /// Normal Codex text paste uses the last active editor, then the primary
    /// composer. A whole-pane highlight never changes this order. — GPT-6.3 Astra
    static func pasteTarget<T>(live: [T], focused: (T) -> Bool, remembered: (T) -> Bool,
                               primary: (T) -> Bool) -> (input: T, source: PasteSource)? {
        for (matches, source) in [(live.filter(focused), PasteSource.focused), (live.filter(remembered), .remembered)] {
            if matches.count > 1 { return nil }
            if let input = matches.first { return (input, source) }
        }
        if live.count == 1 { return (live[0], .sole) }
        let mains = live.filter(primary)
        return mains.count == 1 ? (mains[0], .primary) : nil
    }

    /// Use only attached, visible inputs in the same Codex view, never a search
    /// box, dialog, embedded browser or an input in another window. — GPT-6.3 Astra
    private static func preview(in window: AXUIElement, focused: AXUIElement, lastFocused: AXUIElement?)
        -> (input: AXUIElement, source: PasteSource)? {
        guard let cached = CodexUI.Cache.windowForLocated, CFEqual(cached, window),
              !CFEqual(focused, window), !AX.hasQueuedAction else { return nil }
        let live = CodexUI.Cache.located.outlineInputs.filter { candidate in
            guard let attached: AXUIElement = AX.attribute(candidate.input, kAXWindowAttribute), CFEqual(attached, window),
                  AX.role(candidate.input) == kAXTextAreaRole as String,
                  (AX.attribute(candidate.input, kAXEnabledAttribute) as Bool?) != false,
                  (AX.attribute(candidate.input, "AXHidden") as Bool?) != true,
                  let frame = CodexWindowTracker.axFrame(candidate.input), !frame.isEmpty,
                  let parent = AX.parent(candidate.input),
                  candidate.path.last.map({ CFEqual($0, parent) }) == true ||
                    hasComposerBody(candidate.input) else { return false }
            return true
        }
        guard live.contains(where: { $0.path.contains(where: { CFEqual($0, focused) }) }) else { return nil }
        let chosen = pasteTarget(live: live, focused: { AX.isFocused($0.input) }, remembered: { candidate in
            lastFocused.map { CFEqual($0, candidate.input) } == true
        }, primary: { candidate in
            let ancestry = candidate.path.reversed().lazy.map { node -> PaneClickFocus.Node in
                let classes: [String] = AX.attribute(node, "AXDOMClassList") ?? []
                return .init(role: AX.role(node), subrole: AX.string(node, kAXSubroleAttribute),
                             identifier: AX.string(node, kAXIdentifierAttribute), domIdentifier: AX.string(node, "AXDOMIdentifier"),
                             isConversation: CodexUI.isConversationRegion(node), isMainContent: classes.contains("@container/app-shell-main-content"))
            }
            return PaneClickFocus.Path.pane(in: ancestry) == "main"
        })
        return chosen.map { ($0.input.input, $0.source) }
    }

    /// A new window can expose only the editor's own focus flag, with a scroll
    /// frame between it and the composer. Use the same two recognised wrappers
    /// as drawing. Still require live focus and window attachment separately.
    /// Found and fixed by GPT-6.3 Astra.
    static func hasComposerBody(_ input: AXUIElement) -> Bool {
        guard let container = outlineContainer(of: input) else { return false }
        return CodexComposerFocus.isKnownComposerContainer(container.classes)
    }

    private static func outlineContainer(of input: AXUIElement) -> (element: AXUIElement, classes: [String])? {
        outlineContainer(of: input, parent: AX.parent, classes: { AX.attribute($0, "AXDOMClassList") ?? [] })
    }

    /// Chromium may expose the scrolling frame or input wrapper between the editor and its painted body.
    /// Walk only those two layout layers for display. This never establishes focus or authorises input. — GPT-6.3 Astra
    static func outlineContainer<Element>(of input: Element, parent: (Element) -> Element?, classes: (Element) -> [String])
        -> (element: Element, classes: [String])? {
        guard let direct = parent(input) else { return nil }
        let original = classes(direct)
        var node = direct
        var names = original
        for _ in 0..<2 {
            let scrollFrame = names.contains("overflow-y-auto") && names.contains { $0.hasPrefix("Frame-") }
            guard scrollFrame || names.contains(where: { $0.hasPrefix("ComposerLayoutInput-") }),
                  let next = parent(node) else { break }
            node = next
            names = classes(node)
            if CodexComposerFocus.isKnownComposerContainer(names) { return (node, names) }
        }
        return (direct, original)
    }

    /// Fit the painted box, while retaining the existing text-area fallback if Codex restructures it. — GPT-6.1 Sol
    static func visibleComposerBounds(inputBounds: CGRect, parentBounds: CGRect?, parentClasses: [String]) -> CGRect {
        guard let parentBounds else { return inputBounds }
        // Ethan's “max height” is the visible body. A scrolling editor can extend above or below it,
        // even by more than a screen. Require horizontal fit and real vertical overlap instead of full containment.
        // Keep the one-point paint inset measured on Codex 26.1201.41126. — GPT-6.3 Astra
        guard CodexComposerFocus.isKnownComposerContainer(parentClasses) else {
            return parentBounds.contains(inputBounds) ? parentBounds : inputBounds
        }
        guard inputBounds.minX >= parentBounds.minX, inputBounds.maxX <= parentBounds.maxX,
              !parentBounds.intersection(inputBounds).isEmpty else { return inputBounds }
        let painted = parentBounds.insetBy(dx: 1, dy: 1)
        return inputBounds.minX >= painted.minX && inputBounds.maxX <= painted.maxX ? painted : parentBounds
    }

}

/// Same non-activating floating setup as `BarPanel`, but it ignores the mouse, so clicks and typing reach Codex underneath. — Claude Opus 5.5
final class ComposerOutlinePanel: NSPanel {
    let outlineView: ComposerOutlineView
    private var targetFrame: CGRect?
    private var transitionRevision = 0

    init(style: ComposerOutlineStyle) {
        outlineView = ComposerOutlineView(style: style)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false // Visibility is managed by `ComposerOutline`.
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        contentView = outlineView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Animate the existing layer, not repeated window resizes or Accessibility reads. — GPT-6.1 Sol
    func follow(_ target: CGRect, animateHeight: Bool) {
        guard targetFrame != target else { return } // An unchanged geometry read must not restart or cancel a transition.
        let previousFrame = frame
        let previousPath = outlineView.displayedPath
        targetFrame = target
        transitionRevision += 1 // Removing an interrupted animation calls its completion too; an older completion must never move a newer target back.
        let revision = transitionRevision
        outlineView.cancelTransition()
        guard animateHeight, isVisible, let previousPath else {
            setFrame(target, display: false)
            outlineView.outlineBounds = CGRect(origin: .zero, size: target.size)
            outlineView.layoutSubtreeIfNeeded()
            return
        }
        let envelope = previousFrame.union(target) // Shrinking needs the old path's space until the animation finishes, otherwise its top is clipped.
        var translation = CGAffineTransform(translationX: previousFrame.minX - envelope.minX, y: previousFrame.minY - envelope.minY)
        let start = previousPath.copy(using: &translation)
        setFrame(envelope, display: false)
        outlineView.outlineBounds = target.offsetBy(dx: -envelope.minX, dy: -envelope.minY)
        outlineView.layoutSubtreeIfNeeded()
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.transitionRevision == revision, self.isVisible else { return }
            self.setFrame(target, display: false) // Return the transparent panel to its exact final size; no animation timer or permanently oversized window.
            self.outlineView.outlineBounds = CGRect(origin: .zero, size: target.size)
            self.outlineView.layoutSubtreeIfNeeded()
        }
        outlineView.animateHeight(from: start)
        CATransaction.commit()
    }
}

/// The rounded line and its optional soft glow. It draws nothing inside the composer, so text contrast is unchanged. — Claude Opus 5.5
final class ComposerOutlineView: NSView {
    var style: ComposerOutlineStyle { didSet { if style != oldValue { needsLayout = true } } }
    var outlineBounds: CGRect? { didSet { needsLayout = true } }
    // Ethan saw a solid blue glow while the whole chat held focus. Keep a
    // destination hint, but reserve the solid stroke for actual focus. — GPT-6.3 Astra
    var isPreview = false { didSet { if isPreview != oldValue { needsLayout = true } } }
    private let line = CAShapeLayer()
    var displayedPath: CGPath? { line.presentation()?.path ?? line.path }

    init(style: ComposerOutlineStyle) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        line.fillColor = nil
        line.shadowOffset = .zero
        layer?.addSublayer(line)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true // Redraw sharply after moving to a display with another scale.
    }

    override func layout() {
        super.layout()
        if let scale = window?.backingScaleFactor { line.contentsScale = scale } // A hand-added sublayer stays at 1x otherwise and looks blurry on Retina displays.
        let rect = style.lineRect(inPanel: outlineBounds ?? bounds)
        let radius = style.cornerRadius(for: rect)
        let color = style.color.nsColor.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true) // Only the explicit height animation below may ease; movement and pane switches must not trail behind Codex.
        line.frame = bounds
        line.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        line.shadowPath = line.path?.copy(strokingWithWidth: style.thickness.width, lineCap: .butt, lineJoin: .round, miterLimit: 0) // The known stroke avoids repeatedly deriving the glow's outline during animation.
        line.lineWidth = style.thickness.width
        line.strokeColor = color
        line.shadowColor = color
        line.shadowRadius = ComposerOutlineStyle.glowRadius
        line.lineDashPattern = isPreview ? [6, 5] : nil
        line.opacity = isPreview ? 0.55 : 1
        line.shadowOpacity = style.glows && !isPreview ? 1 : 0
        CATransaction.commit()
    }

    func cancelTransition() { line.removeAllAnimations() }

    /// Ethan's eased height change: a single non-bouncing native Bézier, retargeted from the currently visible path. — GPT-6.1 Sol
    func animateHeight(from path: CGPath?) {
        guard let path else { return }
        for (key, start, end) in [("path", path, line.path),
                                  ("shadowPath", path.copy(strokingWithWidth: style.thickness.width, lineCap: .butt, lineJoin: .round, miterLimit: 0), line.shadowPath)] {
            if key == "shadowPath", !style.glows { continue }
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = start
            animation.toValue = end
            animation.duration = 0.18
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            line.add(animation, forKey: key)
        }
    }
}

extension ComposerOutlineStyle.Color {
    var title: String {
        switch self {
        case .blue: "Blue"
        case .green: "Green"
        case .orange: "Orange"
        case .pink: "Pink"
        case .purple: "Purple"
        case .yellow: "Yellow"
        }
    }

    /// macOS's dark-appearance system colours: bright enough to stand out on both light and dark Codex themes. — Claude Opus 5.5
    var nsColor: NSColor {
        switch self {
        case .blue: NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 1)
        case .green: NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1)
        case .orange: NSColor(srgbRed: 1, green: 0.62, blue: 0.04, alpha: 1)
        case .pink: NSColor(srgbRed: 1, green: 0.22, blue: 0.37, alpha: 1)
        case .purple: NSColor(srgbRed: 0.75, green: 0.35, blue: 0.95, alpha: 1)
        case .yellow: NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1)
        }
    }
}

extension ComposerOutlineStyle.Thickness {
    var title: String {
        switch self {
        case .thin: "Thin"
        case .medium: "Medium"
        case .thick: "Thick"
        }
    }
}
