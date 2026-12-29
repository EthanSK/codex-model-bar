import CodexNativeControls
import AppKit
import ApplicationServices
import CodexModelBarCore

/// Knowledge of Codex's UI as exposed to Accessibility (verified on desktop 26.917).
///
/// Composer area, simplified. The `/model` menu (opened with Codex's own Control+Command+M
/// shortcut) appears above the message box. Desktop 26.924 renders it in a portal;
/// older versions exposed the following adjacent layout:
/// ```
/// AXGroup                                  ← shared parent of menu + composer
///  ├ AXGroup                               ← `/model` menu (only while open)
///  │   └ AXGroup                           ← one section
///  │      ├ AXGroup [AXStaticText "Recent models", "⌃⇧M"]   ← section header
///  │      ├ AXButton "1 Opus 5.5 Extra High Standard"        ← recent configuration
///  │      └ AXButton "2 GPT-6 Sol Max Standard"
///  │   (while searching, a "Matching models" section lists
///  │    AXButton "GPT-6 Sol Workhorse model for coding…")
///  └ AXGroup                               ← composer
///     ├ AXTextArea "Do anything"           ← the message box (title = placeholder)
///     └ AXGroup … AXPopUpButton "Opus 5.5 Extra High"   ← composer model button
/// ```
/// Menu entries are web buttons, but they ignore Accessibility "press"; the switcher
/// picks them with the menu's own keys (1–3, Return). The bar only reads them.
enum CodexUI {
    /// Result of one pass over the chat.
    struct Located {
        var modelButton: AXUIElement?
        var composer: AXUIElement?
        var unpairedFocusedComposer: AXUIElement?
        var scopeAncestors: [AXUIElement] = []
        var outlineInputs: [(input: AXUIElement, path: [AXUIElement])] = []

        var identity: ComposerIdentity<AXUIElement>? {
            composer.map { ComposerIdentity(input: $0, scopeAncestors: scopeAncestors) }
        }
    }

    // Accessed only on AX.queue. Avoid repeating unchanged polling diagnostics.
    private static var lastDiagnostic = ""
    private static var lastDiagnosticAt = Date.distantPast
    static var lookupDiagnostic = "not-read"

    static func identity(_ element: AXUIElement?) -> String {
        guard let element else { return "none" }
        return "\(AX.role(element))#\(String(CFHash(element), radix: 16))"
    }

    /// Extraction of existing focus check; shared with the independent mouse controls.
    static func composerHasFocus(_ composer: AXUIElement, pid: pid_t) -> Bool {
        CodexComposerFocus.hasFocus(composer, pid: pid)
    }

    /// Resolve the focused input first, then a still-attached previous input.
    /// Multiple composers without either identity are deliberately ambiguous.
    /// Returns nil only when `yieldsToActions` stopped the walk for a queued user action.
    static func locate(in window: AXUIElement, models: [CodexModel], previousComposer: AXUIElement?,
                       yieldsToActions: Bool) -> Located? {
        let started = ProcessInfo.processInfo.systemUptime
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return Located() }
        let focused: AXUIElement? = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        var trace: [String] = []
        var interrupted = false
        var inputFlags: Set<String> = []
        var lastRoleNode: AXUIElement?
        var lastRole = ""
        func role(_ node: AXUIElement) -> String {
            if lastRoleNode.map({ CFEqual($0, node) }) != true {
                lastRoleNode = node
                lastRole = AX.role(node)
            }
            return lastRole // The traversal's web-area, model and input predicates share one role IPC per node, without retaining the tree.
        }
        let resolver = ComposerLocator<AXUIElement>(
            children: AX.children, parent: AX.parent,
            isTextArea: {
                let isInput = role($0) == kAXTextAreaRole as String
                if isInput { inputFlags.insert("\(identity($0)):focused=\(AX.isFocused($0))") }
                return isInput
            },
            isModelButton: {
                role($0) == kAXPopUpButtonRole as String
                    && CurrentModelMatcher.isModelButtonTitle(AX.title($0), among: models)
            }, equals: { CFEqual($0, $1) }, hasKeyboardFocus: AX.isFocused,
            isWebArea: { role($0) == "AXWebArea" },
            isConversationRegion: isConversationRegion,
            isInterrupted: {
                guard yieldsToActions, AX.hasQueuedAction else { return false }
                interrupted = true
                return true
            },
            diagnostic: { if trace.count < 40 { trace.append($0) } }
        )
        var unpairedFocusedComposer: AXUIElement?
        var outlineInputs: [(input: AXUIElement, path: [AXUIElement])] = []
        let result = resolver.locate(in: window, focused: focused, previousComposer: previousComposer, onScannedInput: { input, path, paired in
            guard paired || path.last.map({ CodexComposerFocus.isKnownComposerContainer(AX.attribute($0, "AXDOMClassList") ?? []) }) == true else { return }
            outlineInputs.append((input, path))
        }) { input in
            guard let parent = AX.parent(input),
                  CodexComposerFocus.isKnownComposerContainer(AX.attribute(parent, "AXDOMClassList") ?? []) else { return }
            unpairedFocusedComposer = input // Reuse the existing completed window scan; this display hint never becomes an action's paired composer.
        }
        if interrupted {
            Log.info("composer-scan interrupted-for-action duration-ms=\(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))")
            return nil // A partial walk must not replace the last result; the caller keeps it and walks again after the action.
        }
        Log.info("composer-scan duration-ms=\(Int((ProcessInfo.processInfo.systemUptime - started) * 1000)) \(trace.first(where: { $0.hasPrefix("window-scan") }) ?? "unknown")") // Counts/timing only; never log the draft, conversation or embedded page contents.
        let selection = CurrentModelMatcher.selection(forButtonTitle: result.map { AX.title($0.modelButton) } ?? "", among: models)
        lookupDiagnostic = "window=\(identity(window)) focused=\(identity(focused)) previous=\(identity(previousComposer)) selected=\(identity(result?.composer)) model=\(selection.modelID ?? "none") effort=\(selection.effort ?? "none") inputs=[\(inputFlags.sorted().joined(separator: ","))] trace=[\(trace.joined(separator: ";"))]"
        if lookupDiagnostic != lastDiagnostic || Date().timeIntervalSince(lastDiagnosticAt) > 10 {
            Log.info("composer-lookup \(lookupDiagnostic)")
            lastDiagnostic = lookupDiagnostic
            lastDiagnosticAt = Date()
        }
        guard let result else { return Located(unpairedFocusedComposer: unpairedFocusedComposer, outlineInputs: outlineInputs) }
        return Located(modelButton: result.modelButton, composer: result.composer,
                       scopeAncestors: result.scopeAncestors, outlineInputs: outlineInputs)
    }

    /// Extraction of existing pane lookup; keep the passive paired-composer hint.
    static func focusedSpeedInput(in window: AXUIElement) -> AXUIElement? {
        CodexComposerFocus.focusedInput(in: window, previousComposer: pairedComposer(in: window))
    }

    /// The model watcher's proven composer in this exact window; display callers must still check its real internal focus. — GPT-6.1 Sol
    static func pairedComposer(in window: AXUIElement) -> AXUIElement? {
        Cache.windowForLocated.map { CFEqual($0, window) } == true ? Cache.located.composer : nil
    }

    /// Same-window native focused candidate before the model control exists; the outline rechecks its attachment and focused flag. — GPT-6.1 Sol
    static func unpairedFocusedComposer(in window: AXUIElement) -> AXUIElement? {
        Cache.windowForLocated.map { CFEqual($0, window) } == true ? Cache.located.unpairedFocusedComposer : nil
    }
    static func speedConversation(in window: AXUIElement) -> AXUIElement? {
        CodexComposerFocus.conversation(in: window, previousComposer: Cache.windowForLocated.map { CFEqual($0, window) } == true ? Cache.located.composer : nil)
    }
    static func speedInput(in conversation: AXUIElement) -> AXUIElement? {
        CodexComposerFocus.input(in: conversation)
    }

    /// Keep the exposed-image check used by Voice independent of display estimates.
    static func showsSpeedIcon(_ modelButton: AXUIElement) -> Bool {
        speedIndicator(modelButton, measureLayout: false).image
    }

    /// The closed model button can expose just the model, space and effort
    /// even while showing a bolt. Stay within that button on the existing poll.
    static func speedIndicator(_ button: AXUIElement, measureLayout: Bool) -> (image: Bool, layout: SpeedButtonLayout?) {
        let children = AX.children(button)
        var textOnly = true
        for child in children {
            let role = AX.role(child)
            if role != kAXStaticTextRole as String { textOnly = false }
            if role == kAXImageRole as String {
                let classes: [String] = AX.attribute(child, "AXDOMClassList") ?? []
                if classes.contains(where: { $0.contains("ModelPickerTriggerInlineModeIcon") }) { return (true, nil) }
            }
        }
        guard measureLayout, !AX.hasQueuedAction, textOnly, children.count == 3,
              AX.role(button) == kAXPopUpButtonRole as String,
              AX.attribute(button, kAXExpandedAttribute) as Bool? == false,
              let separator: String = AX.attribute(children[1], kAXValueAttribute),
              !separator.isEmpty, separator.allSatisfy(\.isWhitespace),
              let frame = CodexWindowTracker.axFrame(button), !AX.hasQueuedAction,
              let first = CodexWindowTracker.axFrame(children[0]),
              let last = CodexWindowTracker.axFrame(children[2]) else { return (false, nil) }
        return (false, SpeedButtonLayout(button: frame, firstLabel: first, lastLabel: last))
    }

    /// H Chat supplies the title uniquely bound to the active thread UUID. A second
    /// conversation or a conflicting selected row makes that window unsafe to target. — GPT-6.2 Sol
    static func exactConversation(in window: AXUIElement, title: String) -> AXUIElement? {
        var pending = [window]
        var visited = 0
        var conversation: AXUIElement?
        var selectedTitleRows = 0
        while let element = pending.popLast() {
            visited += 1
            guard visited <= 2_500 else { return nil }
            if isConversationRegion(element) {
                guard conversation == nil else { return nil }
                conversation = element
                continue
            }
            let role = AX.role(element)
            if role == kAXButtonRole as String {
                let description = AX.string(element, kAXDescriptionAttribute)
                if description == title || AX.title(element) == title {
                    guard AX.string(element, "AXARIACurrent") == "page" else { return nil }
                    selectedTitleRows += 1
                    guard selectedTitleRows == 1 else { return nil }
                }
            } else if role != kAXStaticTextRole as String && role != kAXImageRole as String {
                pending.append(contentsOf: AX.children(element))
            }
        }
        return conversation
    }

    static func isInConversation(_ element: AXUIElement, pane: AXUIElement) -> Bool {
        var ancestor = AX.parent(element)
        for _ in 0..<20 {
            guard let parent = ancestor else { return false }
            if CFEqual(parent, pane) { return true }
            ancestor = AX.parent(parent)
        }
        return false
    }

    static func isConversationRegion(_ node: AXUIElement) -> Bool {
        AX.string(node, kAXSubroleAttribute) == "AXLandmarkRegion"
            && AX.string(node, kAXDescriptionAttribute) == "Conversation" // Same structural identity measured by Agent Flow's pane_focuser.py; no app-version gate.
    }

    /// The message box's real text (its placeholder counts as empty).
    static func composerText(_ composer: AXUIElement) -> String? {
        guard AX.role(composer) == kAXTextAreaRole as String,
              let value: String = AX.attribute(composer, kAXValueAttribute) else { return nil }
        return ComposerText.visibleText(value: value, placeholder: AX.title(composer))
    }

    /// Confirmation is read-only. Cached controls still supply their live titles;
    /// discover the tree again when the old input stops answering AX calls.
    /// User input or a window change ends the attempt rather than retargeting it.
    struct ConfirmedSelection {
        let located: Located
        let selection: CurrentSelection
    }

    /// `readOriginalAfterUserInput` lets a final step (a model switch presses no further keys)
    /// still read the original input once after a click or key press, instead of reporting a
    /// switch that already happened as failed. Reasoning steps leave it off: they keep pressing
    /// keys, and a click on another task can leave the same input showing a different chat.
    static func confirmSelection(modelID: String, effort: String? = nil, original: Located,
                                 window: AXUIElement, pid: pid_t, models: [CodexModel],
                                 since started: TimeInterval, timeout: TimeInterval = 5,
                                 readOriginalAfterUserInput: Bool = false,
                                 logPrefix: String) -> ConfirmedSelection? {
        guard let identity = original.identity else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var lastState = ""
        repeat {
            let undisturbed = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
                && AX.focusedWindow(pid: pid).map { CFEqual($0, window) } == true
                && !Keyboard.userInteracted(since: started)
            guard undisturbed || readOriginalAfterUserInput else {
                Log.info("\(logPrefix) phase=confirm-stopped reason=user-or-window-changed")
                return nil
            }
            let inputReadable = original.composer.map { AX.role($0) == kAXTextAreaRole as String } ?? false
            let located = Cache.current(window: window, models: models, forceRefresh: !inputReadable) // Read the cached live controls between reasoning steps; a detached input still forces remount discovery instead of freezing on the old element.
            let selection = CurrentModelMatcher.selection(forButtonTitle: located.modelButton.map(AX.title) ?? "",
                                                           among: models)
            let sameContext = located.identity.map { identity.matches($0, equals: { CFEqual($0, $1) }) } ?? false
            let focused = located.composer.map { composerHasFocus($0, pid: pid) } ?? false
            let replaced = located.composer.map { !CFEqual($0, identity.input) } ?? false
            let state = "input=\(self.identity(located.composer)) original=\(self.identity(identity.input)) sameContext=\(sameContext) focused=\(focused) replaced=\(replaced) model=\(selection.modelID ?? "none") effort=\(selection.effort ?? "none") scopes=[\(located.scopeAncestors.map(self.identity).joined(separator: ","))]"
            if state != lastState {
                Log.info("\(logPrefix) phase=confirm \(state)")
                lastState = state
            }
            let userInteracted = Keyboard.userInteracted(since: started)
            if provesSelection(sameContext: sameContext, replaced: replaced, focused: focused,
                               userInteracted: userInteracted, readOriginalAfterUserInput: readOriginalAfterUserInput,
                               selection: selection, modelID: modelID, effort: effort) {
                Log.info("\(logPrefix) phase=confirmed replaced=\(replaced) afterUserInput=\(userInteracted)")
                return ConfirmedSelection(located: located, selection: selection)
            }
            // After a click, key press or window change, that one read is all; never keep polling a context the user left.
            guard undisturbed else {
                Log.info("\(logPrefix) phase=confirm-stopped reason=user-or-window-changed")
                return nil
            }
            usleep(40_000)
        } while ProcessInfo.processInfo.systemUptime < deadline
        Log.info("\(logPrefix) phase=confirm-timeout")
        return nil
    }

    /// Whether one confirmation read proves the requested model and effort.
    ///
    /// The original input's own model button is direct evidence, so with
    /// `readOriginalAfterUserInput` it proves the switch even after a click or key press
    /// (the 2026-09-25 log showed six switches Codex had already applied being reported as
    /// "Failed to switch" this way). A replaced input only matches through a shared scope,
    /// so it still needs keyboard focus and no user input to prove it is the same task.
    static func provesSelection(sameContext: Bool, replaced: Bool, focused: Bool, userInteracted: Bool,
                                readOriginalAfterUserInput: Bool, selection: CurrentSelection,
                                modelID: String, effort: String?) -> Bool {
        guard sameContext, selection.modelID == modelID, effort == nil || selection.effort == effort else { return false }
        return (readOriginalAfterUserInput && !replaced) || (focused && !userInteracted)
    }

    // MARK: - The `/model` menu

    typealias ModelMenu = ModelMenuLocator<AXUIElement>.Menu

    static let recentHeader = "Recent models"
    static let matchingHeader = "Matching models"

    static func ultrafastCommand(near composer: AXUIElement) -> (AXUIElement, SpeedCommandState)? {
        speedCommands(near: composer)?[.ultrafast]
    }

    static func speedCommands(near composer: AXUIElement) -> [ResponseSpeed: (AXUIElement, SpeedCommandState)]? {
        // Follow only this composer's nearest web area; an embedded browser or
        // another window cannot supply the command. Ordinary speed controls lack
        // the slash command's full description and never satisfy this predicate.
        var ancestor = AX.parent(composer)
        var steps = 0
        while let node = ancestor, AX.role(node) != "AXWebArea", steps < 60 {
            ancestor = AX.parent(node)
            steps += 1
        }
        guard let root = ancestor, AX.role(root) == "AXWebArea" else { return nil }
        var stack = AX.children(root), matches: [ResponseSpeed: (AXUIElement, SpeedCommandState)] = [:]
        var count = 0
        while let node = stack.popLast() {
            count += 1
            guard count <= 30_000 else { return nil }
            if AX.role(node) == "AXWebArea" { continue }
            if AX.role(node) == kAXButtonRole as String,
               (AX.attribute(node, kAXEnabledAttribute) as Bool?) == true {
                for speed in [ResponseSpeed.fast, .ultrafast] {
                    if let state = SpeedCommandState.read(title: AX.title(node), speed: speed) {
                        guard matches[speed] == nil else { return nil }
                        matches[speed] = (node, state)
                    }
                }
            }
            stack.append(contentsOf: AX.children(node))
        }
        return matches.isEmpty ? nil : matches
    }

    /// Why the last `modelMenu` call found nothing, for the "did not open" log line.
    static var lastMenuMiss = "not-read"

    /// The typing menu may be a portal anywhere in this composer's web area.
    /// Focus must stay on this composer or the search field inside its model menu.
    static func modelMenu(near composer: AXUIElement) -> ModelMenu? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(composer, &pid) == .success,
              let window = AX.focusedWindow(pid: pid) else { return nil }
        var lastNode: AXUIElement?
        var lastRole = ""
        func role(_ node: AXUIElement) -> String {
            if lastNode.map({ CFEqual($0, node) }) != true { lastNode = node; lastRole = AX.role(node) }
            return lastRole // The menu predicates share one role IPC per node, like composer discovery.
        }
        let locator = ModelMenuLocator<AXUIElement>(children: AX.children,
            isWebArea: { role($0) == "AXWebArea" },
            isButton: { role($0) == kAXButtonRole as String },
            header: {
                guard role($0) == kAXStaticTextRole as String else { return nil }
                let text = AX.string($0, kAXValueAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
                return [recentHeader, matchingHeader].contains(text) ? text : nil
            }, equals: { CFEqual($0, $1) },
            isListBox: {
                role($0) == kAXListRole as String
                    && [AX.title($0), AX.string($0, kAXDescriptionAttribute)].contains("Model")
            },
            isOption: {
                role($0) == kAXMenuItemRole as String
                    || (role($0) == kAXStaticTextRole as String
                        && (AX.attribute($0, kAXSelectedAttribute) as Bool?) != nil
                        && AX.string($0, "AXDOMIdentifier").contains("-option-")) // Live Codex 26.1111 (2026-11-15) gives every static text a selected flag, including each option's name parts and the header's ⌃⌘M; only real options have ids like "_r_1eqg_-option-0".
            }, // Chromium exposes web ARIA options as menu items or selectable static text, not AXButtons.
            isSearchInput: {
                [kAXTextFieldRole as String, kAXComboBoxRole as String].contains(role($0))
                    && [AX.title($0), AX.string($0, kAXDescriptionAttribute)].contains("Model")
            })
        guard let menu = locator.locate(in: window, composer: composer) else { lastMenuMiss = "locator"; return nil }
        guard searchHasFocus(menu.searchInput ?? composer, pid: pid) else {
            let focused: AXUIElement? = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
            lastMenuMiss = "focus search=\(identity(menu.searchInput ?? composer)) focused=\(identity(focused)) parent=\(identity(focused.flatMap(AX.parent))) owner=\(AX.keyboardOwnerPID().map(String.init) ?? "none") frontmost=\(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)"
            return nil
        }
        return menu
    }

    /// Focus check for the model search: the composer, the popup's search field, or,
    /// when Codex hides that field, the Model listbox whose option holds keyboard focus.
    static func searchHasFocus(_ input: AXUIElement, pid: pid_t) -> Bool {
        guard AX.role(input) == kAXListRole as String else { return composerHasFocus(input, pid: pid) }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, AX.keyboardOwnerPID() == pid,
              let focused: AXUIElement = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        else { return false }
        return CFEqual(focused, input) || AX.parent(focused).map { CFEqual($0, input) } == true // Live Codex 26.1111 (2026-11-15): the highlighted option is the listbox's direct child.
    }

    /// ARIA options can expose their visible name as AXValue instead of AXTitle.
    static func modelMenuEntryTitle(_ entry: AXUIElement) -> String {
        let title = AX.title(entry)
        return title.isEmpty ? AX.string(entry, kAXValueAttribute) : title
    }

    /// The menu entry for `target`. Entry titles are Codex's UI-formatted name plus
    /// extras ("1 Opus 5.5 Extra High Standard", "GPT-6 Sol Workhorse model…"), which
    /// `CurrentModelMatcher` maps back to the catalogue entry.
    static func entry(for target: CodexModel, in items: [AXUIElement], among models: [CodexModel]) -> AXUIElement? {
        items.first { CurrentModelMatcher.model(forTitle: AX.title($0), among: models)?.id == target.id }
    }

    /// Shared cache of the located elements, touched only on `AX.queue`.
    /// Polls reuse a recent attached control; explicit switches always re-locate.
    enum Cache {
        static var located = Located()
        static var windowForLocated: AXUIElement?
        /// The focused input or Conversation region at the last walk (see `focusMoved`).
        private static var focusedAtLastWalk: AXUIElement?
        private static var lastLocatedAt = Date.distantPast
        private static var rememberedComposer: AXUIElement?

        /// Returns cached elements when they still look right, otherwise re-locates.
        /// `yieldsToActions` is for the background poll only: a queued action stops its walk and the last result is returned unchanged.
        static func current(window: AXUIElement, models: [CodexModel], forceRefresh: Bool = false,
                            yieldsToActions: Bool = false) -> Located {
            if windowForLocated.map({ !CFEqual($0, window) }) ?? true { rememberedComposer = nil }
            if !forceRefresh, located.modelButton == nil,
               windowForLocated.map({ CFEqual($0, window) }) == true,
               Date().timeIntervalSince(lastLocatedAt) < 1, !focusMoved(window: window) {
                return located // A loading/missing composer must not trigger four whole-window walks a second; focus events still bypass this short negative cache.
            }
            if !forceRefresh, let cachedWindow = windowForLocated, CFEqual(cachedWindow, window),
               let button = located.modelButton,
               Date().timeIntervalSince(lastLocatedAt) < 5,
               located.composer.map({ AX.role($0) == kAXTextAreaRole as String }) == true,
               CurrentModelMatcher.isModelButtonTitle(AX.title(button), among: models),
               !focusMoved(window: window) {
                return located
            }
            guard let fresh = locate(in: window, models: models, previousComposer: rememberedComposer,
                                     yieldsToActions: yieldsToActions) else {
                return windowForLocated.map { CFEqual($0, window) } == true ? located : Located() // Timestamps stay old, so the next poll walks again once the action has run.
            }
            located = fresh
            // A render gap should not erase the last input identity. The resolver
            // still requires it to be paired in the next live window scan.
            if let composer = located.composer { rememberedComposer = composer }
            windowForLocated = window
            focusedAtLastWalk = focusedElement(window: window)
            lastLocatedAt = Date()
            return located
        }

        /// A newly focused Conversation region also invalidates the cache after a main/side body click.
        /// Remembering the element means an unchanged container or code editor triggers one walk, not one every poll.
        static func focusMoved(window: AXUIElement) -> Bool {
            guard let focused = focusedElement(window: window) else { return false }
            if let composer = located.composer, CFEqual(focused, composer) { return false }
            if let last = focusedAtLastWalk, CFEqual(last, focused) { return false }
            return true
        }

        /// Read the app's focused element, including a chat region whose input is not focused yet.
        private static func focusedElement(window: AXUIElement) -> AXUIElement? {
            var pid: pid_t = 0
            guard AXUIElementGetPid(window, &pid) == .success,
                  let focused: AXUIElement = AX.attribute(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute) else { return nil }
            return focused
        }

        static func invalidate() {
            located = Located()
            windowForLocated = nil
            focusedAtLastWalk = nil
            rememberedComposer = nil
            lastLocatedAt = .distantPast
        }
    }
}
