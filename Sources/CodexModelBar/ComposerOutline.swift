import AppKit
import ApplicationServices
import QuartzCore
import CodexModelBarCore
import CodexNativeControls

/// Draws a coloured outline around Codex's own focused composer, including while Agent Flow's typing panel holds the keyboard, so Ethan can see the normal paste destination in either pane.
///
/// It reads focus only: it never moves focus, reads draft text or changes a macOS setting. — Claude Opus 5.5; GPT-6.1 Sol
final class ComposerOutline: NSObject {
    private(set) var style: ComposerOutlineStyle
    private let defaults: UserDefaults
    private var panel: ComposerOutlinePanel?
    private var composerBounds: CGRect? // The outlined composer box in top-left screen coordinates, as Accessibility and the tracker report them; nil while hidden.
    private var snapshot = CodexWindowTracker.Snapshot(codexPID: nil, windowFrame: nil, codexIsFrontmost: false)
    private var trackedInput: AXUIElement? // The last outlined composer. While it stays focused, following it needs no ancestor walk.
    private var trackedKeyboardOwnerPID: pid_t? // Logs a keyboard handoff once, rather than on every geometry read.
    private var timer: Timer?
    private var readInFlight = false
    private var readPending = false
    private var readRevision = 0 // Bumped by stopWatching, like the model watcher's revision, so a read that started before Codex lost the foreground can't draw after Codex comes back.

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = Preferences.composerOutline(in: defaults)
    }

    deinit { timer?.invalidate() }

    /// Follows the window tracker. Hides at once when Codex stops being the frontmost app, and reads focus again when it returns. — Claude Opus 5.5
    func update(for snapshot: CodexWindowTracker.Snapshot) {
        self.snapshot = snapshot
        guard style.isShown, snapshot.codexIsFrontmost, snapshot.codexPID != nil else { // Codex must stay frontmost; its actual focused input also remains outlined while Agent Flow's non-activating typing panel holds the keyboard. Ethan rejected system-wide Full Keyboard Access because its ring appeared over other apps; do not reintroduce it (2026-12-07, Codex chat 01a250e2-0e71-7581-9664-340fb0c2b7e3).
            stopWatching(reason: style.isShown ? "codex-not-frontmost" : "turned-off")
            return
        }
        if let composerBounds, !isOnScreen(composerBounds) { hide(reason: "window-off-screen") }
        if composerBounds != nil { refresh() } // A moved or resized window publishes at the tracker's 30 Hz; re-reading then keeps the outline on the composer during a drag.
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.refresh() } // Composer growth while typing sends no focus notification. Runs only while Codex is frontmost, like the model watcher's poll.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    /// Reads Codex's own focused composer. Its focus notifications move the outline as soon as focus does. — Claude Opus 5.5; GPT-6.1 Sol
    func refresh() {
        guard style.isShown, snapshot.codexIsFrontmost, let pid = snapshot.codexPID, AX.isTrusted else { return }
        guard !readInFlight else { readPending = true; return }
        readInFlight = true
        let trackedInput = self.trackedInput
        let requestRevision = readRevision
        AX.queue.async { [weak self] in
            let yielded = AX.hasQueuedAction // A queued toolbar or Agentic Mouse action runs next; the timer reads again shortly, as the model watcher's poll does.
            let read = yielded ? nil : Self.focusedComposer(pid: pid, trackedInput: trackedInput)
            DispatchQueue.main.async {
                guard let self else { return }
                self.readInFlight = false
                if !yielded, self.style.isShown, self.snapshot.codexIsFrontmost, self.snapshot.codexPID == pid { // The tracker may have hidden the outline while this read waited behind other Accessibility work.
                    if self.readRevision != requestRevision || NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { // This read's frontmost check ran earlier on AX.queue. If Ethan switched apps since, the snapshot above changes only on the tracker's next activation notification or 33 ms tick, so recheck live right before drawing, as ModelSwitcher does before acting; otherwise the ring could flash over the other app (review of Codex chat 01a250e2-0e71-7581-9664-340fb0c2b7e3). Found by GPT-6.1 Sol. Fixed by Claude Opus 5.5.
                        if read != nil { Log.info("composer-outline dropped-read reason=codex-left-during-read") } // Shows the drop in real use; bounded by app switches that land during a read.
                        self.hide(reason: "codex-left-during-read")
                    } else {
                        let previousInput = self.trackedInput
                        self.trackedInput = read?.input
                        if let read, self.isOnScreen(read.composerBounds) {
                            if self.trackedKeyboardOwnerPID != read.keyboardOwnerPID || previousInput.map({ CFEqual($0, read.input) }) != true {
                                Log.info("composer-outline target keyboard-owner=\(read.keyboardOwnerPID) codex-pid=\(pid) input-hash=\(CFHash(read.input)) frame=\(read.composerBounds)") // Only ownership or input changes are logged; no draft text is read.
                            }
                            self.trackedKeyboardOwnerPID = read.keyboardOwnerPID
                            self.show(around: read.composerBounds)
                        } else {
                            self.hide(reason: read == nil ? "no-focused-composer" : "window-off-screen")
                        }
                    }
                }
                if self.readPending {
                    self.readPending = false
                    self.refresh()
                }
            }
        }
    }

    /// The "Composer outline" submenu for the toolbar's right-click menu. — Claude Opus 5.5
    func menuItem() -> NSMenuItem {
        let menu = NSMenu()
        menu.addItem(item("Show", action: #selector(toggleShown), isOn: style.isShown))
        menu.addItem(.separator())
        for color in ComposerOutlineStyle.Color.allCases {
            menu.addItem(item(color.title, action: #selector(chooseColor(_:)), isOn: style.color == color, value: color.rawValue))
        }
        menu.addItem(.separator())
        for thickness in ComposerOutlineStyle.Thickness.allCases {
            menu.addItem(item(thickness.title, action: #selector(chooseThickness(_:)), isOn: style.thickness == thickness, value: thickness.rawValue))
        }
        menu.addItem(.separator())
        menu.addItem(item("Glow", action: #selector(toggleGlow), isOn: style.glows))
        let parent = NSMenuItem(title: "Composer outline", action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }

    // MARK: - Showing and hiding

    private func show(around composer: CGRect) {
        let wasHidden = panel == nil
        let panel = self.panel ?? ComposerOutlinePanel(style: style)
        self.panel = panel
        composerBounds = composer
        panel.outlineView.style = style
        let frame = CodexWindowTracker.cocoa(style.panelFrame(aroundComposer: composer))
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if wasHidden { Log.info("composer-outline shown") }
    }

    private func hide(reason: String) {
        trackedKeyboardOwnerPID = nil
        guard let panel else { return }
        self.panel = nil
        composerBounds = nil
        panel.close() // Released like a hidden toolbar panel, which would otherwise stay registered on every Space.
        Log.info("composer-outline hidden reason=\(reason)")
    }

    private func stopWatching(reason: String) {
        readRevision += 1
        timer?.invalidate()
        timer = nil
        trackedInput = nil
        hide(reason: reason)
    }

    /// Codex can stay frontmost on an empty Space; the tracker lists only the Codex windows on screen now. — Claude Opus 5.5
    private func isOnScreen(_ composer: CGRect) -> Bool {
        snapshot.taskWindows.contains { $0.bounds.contains(CGPoint(x: composer.midX, y: composer.midY)) }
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

    /// The keyboard may stay in Agent Flow's typing panel while Codex remains the front app and normal paste returns to Codex's own input. Other apps never qualify. — GPT-6.1 Sol
    static func hasOutlineKeyboardContext(codexPID: pid_t, frontmostPID: pid_t?, keyboardOwnerPID: pid_t?, agentFlowPIDs: Set<pid_t>) -> Bool {
        guard frontmostPID == codexPID, let keyboardOwnerPID else { return false }
        return keyboardOwnerPID == codexPID || agentFlowPIDs.contains(keyboardOwnerPID)
    }

    /// Codex's actual focused composer and its visible box, including its keyboard handoff to Agent Flow. Call on `AX.queue`. — Claude Opus 5.5; GPT-6.1 Sol
    private static func focusedComposer(pid: pid_t, trackedInput: AXUIElement?) -> (input: AXUIElement, composerBounds: CGRect, keyboardOwnerPID: pid_t)? {
        let keyboardOwnerPID = AX.keyboardOwnerPID()
        let agentFlowPIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.agentFlowBundleID).map(\.processIdentifier))
        guard hasOutlineKeyboardContext(codexPID: pid, frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                        keyboardOwnerPID: keyboardOwnerPID, agentFlowPIDs: agentFlowPIDs),
              let keyboardOwnerPID else { return nil }
        let focused: AXUIElement? = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        let input: AXUIElement?
        if let trackedInput, let focused, CFEqual(trackedInput, focused) {
            input = trackedInput // Already identified as a composer when first outlined.
        } else {
            input = AX.focusedWindow(pid: pid).flatMap { CodexComposerFocus.focusedInput(in: $0, previousComposer: trackedInput) } // Only a chat composer inside a Conversation qualifies; other text fields and question-card answer boxes do not.
        }
        guard let input,
              CodexComposerFocus.hasInternalFocus(input, pid: pid), // Display only: Agent Flow Primary captures no recipient and returns the keyboard to this real Codex input. Never guess the last pane or loosen the action handlers' `hasFocus` check (Ethan, Codex chat 01a250e2-0e71-7581-9664-340fb0c2b7e3).
              let inputBounds = CodexWindowTracker.axFrame(input) else { return nil }
        let parent = AX.parent(input)
        let box = parent.flatMap(CodexWindowTracker.axFrame)
        let classes: [String] = parent.flatMap { AX.attribute($0, "AXDOMClassList") } ?? []
        return (input, visibleComposerBounds(inputBounds: inputBounds, parentBounds: box, parentClasses: classes), keyboardOwnerPID)
    }

    /// Fit the painted box, while retaining the existing text-area fallback if Codex restructures it. — GPT-6.1 Sol
    static func visibleComposerBounds(inputBounds: CGRect, parentBounds: CGRect?, parentClasses: [String]) -> CGRect {
        guard let parentBounds, parentBounds.contains(inputBounds) else { return inputBounds }
        // Ethan's "slight gap": native edge pixels on Codex 26.1201.41126 put this layout body's paint one point inside its AX frame. Apply that fit only to the measured component, matching the CSS-module base name rather than its changing hash; never shrink a bare text area or an unknown replacement container. The outline path and radius then follow this painted box. — GPT-6.1 Sol
        guard parentClasses.contains(where: { $0.hasPrefix("ComposerLayoutBody-") }) else { return parentBounds }
        let paintedBounds = parentBounds.insetBy(dx: 1, dy: 1)
        return paintedBounds.contains(inputBounds) ? paintedBounds : parentBounds
    }
}

/// Same non-activating floating setup as `BarPanel`, but it ignores the mouse, so clicks and typing reach Codex underneath. — Claude Opus 5.5
final class ComposerOutlinePanel: NSPanel {
    let outlineView: ComposerOutlineView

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
}

/// The rounded line and its optional soft glow. It draws nothing inside the composer, so text contrast is unchanged. — Claude Opus 5.5
final class ComposerOutlineView: NSView {
    var style: ComposerOutlineStyle { didSet { if style != oldValue { needsLayout = true } } }
    private let line = CAShapeLayer()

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
        let rect = style.lineRect(inPanel: bounds)
        let radius = style.cornerRadius(for: rect)
        let color = style.color.nsColor.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true) // Follow the composer instantly; implicit layer animations would trail behind it.
        line.frame = bounds
        line.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        line.lineWidth = style.thickness.width
        line.strokeColor = color
        line.shadowColor = color
        line.shadowRadius = ComposerOutlineStyle.glowRadius
        line.shadowOpacity = style.glows ? 1 : 0
        CATransaction.commit()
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
