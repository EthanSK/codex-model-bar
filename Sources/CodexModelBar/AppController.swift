import CodexNativeControls
import AppKit
import ServiceManagement
import CodexModelBarCore

/// Wires everything together:
///  - `CodexWindowTracker` tells us where each Codex window is and whether Codex is in front,
///  - `BarPanel`/`BarView` draw one toolbar under each Codex window or beside the floating Flow HUD,
///  - `ModelCatalogService` supplies the model list,
///  - `CurrentModelWatcher` highlights the open chat's model,
///  - `ModelSwitcher` performs a switch when a button is clicked.
final class AppController: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    /// One toolbar for one Codex window. An idle window's bar keeps its last reading: only the focused window is read live, so no extra background Accessibility walks (Ethan's multi-window default, 2026-11-08, Claude session 1b5d58ef).
    private final class WindowBar {
        let view = BarView(frame: .zero)
        private(set) var panel: BarPanel?

        func place(frame: CGRect, obstructingWindows: [CGRect]) -> BarPanel {
            let visiblePanel = panel ?? BarPanel()
            if panel == nil {
                panel = visiblePanel
                visiblePanel.contentView = view
            }
            visiblePanel.place(frame: frame, obstructingWindows: obstructingWindows)
            return visiblePanel
        }

        /// A hidden panel can stay registered on every Space. Release the native window and keep the bar's last model reading. Found and fixed by GPT-6.2 Sol. — GPT-6.2 Sol
        func dismiss() {
            guard let panel else { return }
            self.panel = nil
            view.hideStatus()
            panel.close()
        }
    }

    private let tracker = CodexWindowTracker()
    private var bars: [CGWindowID: WindowBar] = [:]
    private var latestReading: (selection: CurrentSelection, windowBounds: CGRect)? // Kept so a window's first reading is not lost when it arrives before the tracker has listed that window.
    private let catalog = ModelCatalogService()
    private let watcher = CurrentModelWatcher()
    private let switcher = ModelSwitcher()
    private let reasoningSwitcher = ReasoningSwitcher()
    private let speedSwitcher = SpeedSwitcher()
    private let composerOutline = ComposerOutline()
    private let paneClickFocus = PaneClickFocusController()
    private let arrowScroll = ArrowScrollController()
    private lazy var voiceSpeedCommand = VoiceSpeedCommand { [weak self] request, reply in
        guard let self else { reply(VoiceSpeedReceipt(request, reason: "bar-unavailable")); return }
        self.selectVoiceSpeed(request, reply: reply)
    }
    private lazy var voiceSetupCommand = VoiceSetupCommand { [weak self] request, reply in
        guard let self else { reply(VoiceSetupReceipt(request, reason: "bar-unavailable")); return }
        self.setupVoice(request, reply: reply)
    }
    private var settingsWindow: ModelBarSettingsWindowController?
    private weak var settingsBar: WindowBar? // The toolbar which opened Settings, never an arbitrary frontmost one.
    private var settingsDefaultsObserver: NSObjectProtocol?
    private var updater: AppUpdater?
    private var hasClaudeSetupInProgress = false
    private var deferredClaudeSetupResult: AppSetup.ClaudeSetupResult?
    /// The button beside Codex's floating Voice pill that reveals the live Voice chat. Independent of the bars: the pill floats over every app, so this follows it, not Codex's windows.
    private lazy var voiceChatJump = VoiceChatJump(codexApp: { [weak self] in self?.tracker.codexApp })

    /// Every model Codex offers (before the user's show/hide choices).
    private var allModels: [CodexModel] = []
    private var refreshTimer: Timer?
    private var cacheWatchTimer: Timer?
    private var lastCodexCacheModification: Date?
    private var trustTimer: Timer?
    private var lastToolbarVisibilityContext: String?

    private var barViews: [BarView] { bars.values.map(\.view) }

    private var visibleModels: [CodexModel] {
        let hidden = Preferences.hiddenModelIDs
        return allModels.filter { !$0.hidden && !hidden.contains($0.id) }
    }

    func applicationDidResignActive(_ notification: Notification) {
        MainActor.assumeIsolated { settingsWindow?.returnOnClose = nil }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("startup version=\(AppInfo.version) build=\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "dev") pid=\(ProcessInfo.processInfo.processIdentifier)")
        Log.startSelectionTrace()
        Log.resourcesIfNeeded()
        AppSetup.start()
        updater = AppUpdater(mayInstall: { [weak self] in
            guard let self else { return false }
            return !self.switcher.isBusy && !self.reasoningSwitcher.isBusy && !self.speedSwitcher.isBusy
                && !self.hasClaudeSetupInProgress
        })
        updater?.start()
        // Instant startup from the cached list, then refresh from Codex itself.
        applyModels(catalog.loadCachedModels())
        refreshModels()
        // Codex clients share this cache. Merge new observations after sign-in or
        // refresh without discarding models missing from one client's snapshot.
        lastCodexCacheModification = catalog.codexCacheModificationDate
        cacheWatchTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            Log.resourcesIfNeeded()
            let modified = self.catalog.codexCacheModificationDate
            guard modified != self.lastCodexCacheModification else { return }
            self.lastCodexCacheModification = modified
            self.refreshModels()
        }
        // Codex's catalogue rarely changes; refresh every 30 minutes (and on demand
        // from the right-click menu).
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            self?.refreshModels()
        }

        watcher.onChange = { [weak self] selection, windowBounds in
            guard let self, let windowBounds else { return } // With no window to credit it to, every bar keeps its last reading.
            self.latestReading = (selection, windowBounds)
            self.applyLatestReading()
        }
        watcher.onFocusChange = { [weak self] in
            self?.barViews.forEach { $0.cancelReasoningPreview() }
            self?.composerOutline.refresh()
        }
        watcher.onFocusedWindowChange = { [weak self] in self?.tracker.fullScan() }
        tracker.onChange = { [weak self] snapshot in self?.layout(for: snapshot) }
        tracker.start() // The former guessed click resolver stays removed; PaneClickFocusController now requires the live Conversation proof from Agent Flow's helper (task 01a250e2-0e71-7581-9664-340fb0c2b7e3).
        paneClickFocus.onHighlightWait = { [weak self] bounds, deadline in
            guard let self, let id = self.tracker.snapshot.focusedWindowID,
                  self.tracker.snapshot.taskWindow(matching: bounds)?.id == id,
                  let bar = self.bars[id], bar.panel?.isVisible == true else { return }
            bar.view.showHighlightWait(until: deadline)
        }
        paneClickFocus.onHighlightEnd = { [weak self] in self?.barViews.forEach { $0.endHighlightWait() } }
        paneClickFocus.start()
        voiceChatJump.start()
        voiceSpeedCommand.start()
        voiceSetupCommand.start()

        configureSettingsMenu()
        registerLoginItemOnFirstLaunch()
        updateTrustStatus(prompt: true)
        // macOS gives no notification when Accessibility is granted, so poll gently.
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.updateTrustStatus(prompt: false)
        }
        DispatchQueue.main.async { [weak self] in self?.runClaudeSetup(install: true, automatic: true) }
    }

    // MARK: - Layout and visibility

    /// Positions or hides one bar per Codex window for the latest tracker snapshot.
    private func layout(for snapshot: CodexWindowTracker.Snapshot) {
        watcher.update(pid: snapshot.codexIsFrontmost ? snapshot.codexPID : nil, models: allModels)
        composerOutline.update(for: snapshot)
        refreshArrowScroll()

        let shownWindows = snapshot.shouldShowToolbar ? snapshot.taskWindows.filter { !$0.isMostlyCovered } : [] // A covered window's bar hides; it would otherwise float over the window hiding it (Ethan's multi-window default, Claude session 1b5d58ef).
        var shownWindowIDs = Set<CGWindowID>()
        var placedBarFrames: [CGRect] = [] // Frontmost windows place first, so two overlapping windows' bars cannot land on each other.
        var barContexts: [String] = []
        var barResults: [String] = []
        var madeBar = false
        for window in shownWindows {
            guard let windowScreen = screen(containing: window.frame) else { continue }
            let existingBar = bars[window.id]
            let bar = existingBar ?? makeBar(for: window.id)
            madeBar = madeBar || existingBar == nil
            bar.view.availableWidth = windowScreen.visibleFrame.width // Measure the normal strip every time; using the already-moved/wrapped bar would alternate between anchors.
            let normalFrame = BarPlacement.place(window: window.frame, visibleFrame: windowScreen.visibleFrame,
                                                 contentSize: bar.view.preferredSize)
            let flow = snapshot.agentFlowHUDFrame(overlapping: normalFrame) // Ethan only wants the bar beside Flow when Flow covers its normal position (task 01a0d315-7d5e-7be0-bc08-80626ca0729b).
            let targetScreen = flow.flatMap { screen(containing: $0) } ?? windowScreen
            let obstructingWindows = snapshot.agentFlowPanelFrames + shownWindows.filter { $0.id != window.id }.map(\.frame) + placedBarFrames // A covered window is left out: its bar is hidden and most of it cannot be seen, so a bar need not dodge it.
            bar.view.availableWidth = targetScreen.visibleFrame.width // Measure the normal horizontal row first; the placement rule compares both windows before choosing any narrower region.
            let frame = BarPlacement.place(
                window: window.frame,
                visibleFrame: targetScreen.visibleFrame,
                contentSize: bar.view.preferredSize,
                agentFlowHUD: flow,
                obstructingWindows: obstructingWindows,
                contentSizeForWidth: { width in
                    bar.view.availableWidth = width
                    return bar.view.preferredSize
                }
            )
            bar.view.availableWidth = frame.width // Drawing uses the same width that fitted the selected clear region, never the last rejected candidate.
            bar.view.obstructingWindows = [window.frame] + obstructingWindows // Floating notices must avoid the same Codex/Flow content as the toolbar.
            let panel = bar.place(frame: frame, obstructingWindows: snapshot.agentFlowPanelFrames) // Only Flow's panels raise the bar's level; other Codex windows are normal level, below it already.
            placedBarFrames.append(frame)
            shownWindowIDs.insert(window.id)
            barContexts.append("\(window.id):has-flow=\(flow != nil):display=\(targetScreen.localizedName)")
            barResults.append("\(window.id):frame=\(frame):level=\(panel.level.rawValue)")
        }
        for (id, bar) in bars where !shownWindowIDs.contains(id) {
            bar.dismiss()
            if !CodexWindowTracker.windowExists(id) { bars[id] = nil } // Keep the view and last reading across Spaces and minimisation.
        }
        if madeBar { applyLatestReading() }
        MainActor.assumeIsolated {
            if let window = settingsWindow, window.window?.isVisible == true,
               window.settings.snapshot.canShowToolbar != (settingsToolbar != nil) {
                window.settings.refresh()
            }
        }
        offerClaudeSetupHint()

        let context = "requested=\(snapshot.shouldShowToolbar) codex-frontmost=\(snapshot.codexIsFrontmost) codex-context=\(snapshot.toolbarContextIsActive) frontmost-pid=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0) task-windows=\(snapshot.taskWindows.count) shown=[\(barContexts.joined(separator: ","))]"
        if lastToolbarVisibilityContext != context {
            Log.info("toolbar-presentation \(context) flow-panels=\(snapshot.agentFlowPanelFrames.count) bars=[\(barResults.joined(separator: ","))] app-hidden=\(NSApp.isHidden)") // Log the result and chosen display on visibility/context changes, without logging every drag frame.
            lastToolbarVisibilityContext = context
        }
    }

    /// Builds the bar for a newly seen window, already showing the current model list.
    private func makeBar(for windowID: CGWindowID) -> WindowBar {
        let bar = WindowBar()
        bar.view.onOpenSettings = { [weak self] in self?.openSettings(from: windowID) }
        bar.view.onSelect = { [weak self] model in self?.switchTo(model, from: windowID) }
        bar.view.onSelectEffort = { [weak self] effort in self?.changeEffort(to: effort, from: windowID) }
        bar.view.onCycleSpeed = { [weak self] in self?.changeSpeed(.cycle, from: windowID) }
        bar.view.onStatusClick = { [weak self] in self?.statusClicked() }
        bar.view.menuProvider = { [weak self] in
            guard let self else { return NSMenu() }
            return self.makeMenu(for: windowID, models: self.allModels)
        }
        bar.view.setCatalogModels(allModels)
        bar.view.setModels(visibleModels)
        bar.view.onSizeChange = { [weak self] in // Set after the first `setModels` so building a bar inside `layout` cannot restart it.
            guard let self else { return }
            self.layout(for: self.tracker.snapshot)
        }
        if lastTrusted == false { showAccessibilityStatus(on: bar.view) }
        bars[windowID] = bar
        return bar
    }

    /// Shows the watcher's newest reading on the bar of the window it came from.
    private func applyLatestReading() {
        guard let reading = latestReading,
              let window = tracker.snapshot.taskWindow(matching: reading.windowBounds), let bar = bars[window.id] else { return }
        bar.view.setCurrentSelection(reading.selection)
        let offered = allModels.first { $0.id == reading.selection.modelID }?.speedTiers ?? []
        bar.view.setCurrentSpeed(reading.selection.verifiedVoiceSpeed ??
            speedSwitcher.observe(iconVisible: reading.selection.speedIconVisible, offered: offered,
                                  saved: reading.selection.savedSpeed))
    }

    /// The bar that reports an action: the clicked bar, or the focused window's for Agentic Mouse URLs.
    private func actingBar(for windowID: CGWindowID?) -> BarView? {
        (windowID ?? tracker.snapshot.focusedWindowID).flatMap { bars[$0]?.view }
    }

    /// A click on another window's bar acts on that window. The raise runs on the queue every switcher uses, so the action queued next finds it focused (Ethan's multi-window default, Claude session 1b5d58ef). Agentic Mouse passes nil and keeps targeting the focused window.
    private func raiseWindow(_ windowID: CGWindowID?, pid: pid_t) {
        guard let windowID, let bounds = tracker.snapshot.taskWindows.first(where: { $0.id == windowID })?.bounds else { return }
        AX.enqueueAction { CodexWindowTracker.raise(windowAt: bounds, pid: pid) }
    }

    /// The screen showing most of the window.
    private func screen(containing rect: CGRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            a.frame.intersection(rect).area < b.frame.intersection(rect).area
        }.flatMap { $0.frame.intersects(rect) ? $0 : nil }
    }

    // MARK: - Models

    private func refreshModels(forceAppServer: Bool = false) {
        catalog.refresh(codexAppURL: tracker.codexApp?.bundleURL, forceAppServer: forceAppServer) { [weak self] models in
            guard let self else { return }
            if let models, !models.isEmpty {
                self.applyModels(models)
            } else if self.allModels.isEmpty {
                self.barViews.forEach { $0.showStatus("Failed to load models", color: .systemOrange) }
            }
        }
    }

    private func applyModels(_ models: [CodexModel]) {
        // Hidden catalogue entries can still be selected in an existing task.
        // Keep them available to the reader and slider, while hiding their buttons.
        allModels = models
        refreshSettings()
        let hidden = Preferences.hiddenModelIDs
        Log.info("catalog-apply known=[\(models.map(\.id).joined(separator: ","))] visible=[\(models.filter { !$0.hidden && !hidden.contains($0.id) }.map(\.id).joined(separator: ","))]")
        barViews.forEach {
            $0.setCatalogModels(allModels)
            $0.setModels(visibleModels)
        }
        watcher.update(pid: tracker.snapshot.codexIsFrontmost ? tracker.snapshot.codexPID : nil, models: allModels)
        layout(for: tracker.snapshot)
    }

    // MARK: - Switching

    /// Publishes native canonical observations only to the exact focused window's visible bar. — GPT-6.1 Sol
    private func setupVoice(_ request: VoiceSetupRequest, reply: @escaping (VoiceSetupReceipt) -> Void) {
        guard request.isCurrent, AX.isTrusted, let call = VoiceSpeedRequest.Call(request.callToken),
              let codex = tracker.codexApp, codex.processIdentifier == call.pid, codex.isActive else {
            reply(VoiceSetupReceipt(request, reason: "codex-or-accessibility-unavailable")); return
        }
        guard !switcher.isBusy, !reasoningSwitcher.isBusy, !speedSwitcher.isBusy else {
            reply(VoiceSetupReceipt(request, reason: "busy")); return
        }
        guard let focused = tracker.snapshot.focusedWindowID, bars[focused]?.panel?.isVisible == true else {
            reply(VoiceSetupReceipt(request, reason: "indicator-unavailable")); return
        }
        let started = ProcessInfo.processInfo.systemUptime
        watcher.setSuspended(true)
        barViews.forEach { $0.setBusySpeed(true) }
        switcher.setupVoice(request, models: allModels, codex: codex) { [weak self] receipt, bounds, composer, selection in
            guard let self else { reply(VoiceSetupReceipt(request, reason: "bar-unavailable")); return }
            defer {
                self.barViews.forEach { $0.setBusySpeed(false) }
                self.watcher.setSuspended(false)
                self.updater?.resumeIfIdle()
            }
            var receipt = receipt
            guard receipt.result != .refused else { reply(receipt); return }
            guard request.isCurrent, !Keyboard.userInteracted(since: started), codex.isActive,
                  let bounds, let composer, let selection,
                  selection.modelID == receipt.afterModel, selection.effort == receipt.afterReasoning,
                  let focusedID = self.tracker.snapshot.focusedWindowID,
                  let matching = self.tracker.snapshot.taskWindow(matching: bounds), matching.id == focusedID,
                  let bar = self.bars[focusedID], bar.panel?.isVisible == true else {
                receipt.result = .refused; receipt.reason = "indicator-unavailable"; reply(receipt); return
            }
            if request.independent {
                bar.view.setCurrentSelection(selection)
                reply(receipt)
                return
            }
            guard let speed = ResponseSpeed.allCases.first(where: { $0.rawValue.lowercased() == receipt.selectedSpeed }) else {
                receipt.result = .refused; receipt.reason = "indicator-unavailable"; reply(receipt); return
            }
            self.watcher.confirmVoiceSpeed(speed, composer: composer, title: request.chatTitle, model: selection)
            bar.view.setCurrentSelection(selection)
            bar.view.setCurrentSpeed(speed)
            receipt.displaySpeed = bar.view.displayedSpeed?.rawValue.lowercased()
            if receipt.displaySpeed != receipt.selectedSpeed {
                receipt.result = .refused; receipt.reason = "indicator-unconfirmed"
            }
            reply(receipt)
        }
    }

    /// Confirms the exact post-launch selection and updates only its visible bar. — GPT-6.2 Sol
    private func selectVoiceSpeed(_ request: VoiceSpeedRequest, reply: @escaping (VoiceSpeedReceipt) -> Void) {
        guard request.isCurrent, let speed = request.requestedSpeed, AX.isTrusted, let call = VoiceSpeedRequest.Call(request.callToken),
              let codex = tracker.codexApp, codex.processIdentifier == call.pid, codex.isActive else {
            reply(VoiceSpeedReceipt(request, reason: "codex-or-accessibility-unavailable")); return
        }
        guard !switcher.isBusy, !reasoningSwitcher.isBusy, !speedSwitcher.isBusy else {
            reply(VoiceSpeedReceipt(request, reason: "busy")); return
        }
        guard let focused = tracker.snapshot.focusedWindowID, bars[focused]?.panel?.isVisible == true else {
            reply(VoiceSpeedReceipt(request, reason: "indicator-unavailable")); return
        }
        let started = ProcessInfo.processInfo.systemUptime
        watcher.setSuspended(true)
        barViews.forEach { $0.setBusySpeed(true) }
        switcher.selectVoiceSpeed(request, models: allModels, codex: codex) { [weak self] result, bounds, composer in
            guard let self else { reply(VoiceSpeedReceipt(request, reason: "bar-unavailable")); return }
            defer {
                self.barViews.forEach { $0.setBusySpeed(false) }
                self.watcher.setSuspended(false)
                self.updater?.resumeIfIdle()
            }
            let selection: CurrentSelection
            let status: VoiceSpeedReceipt.Result
            switch result {
            case .switched(let selected): selection = selected; status = .applied
            case .alreadyCurrent(let selected): selection = selected; status = .alreadySelected
            case .failed(let reason, _): reply(VoiceSpeedReceipt(request, reason: reason)); return
            case .requested, .cancelledForTyping:
                reply(VoiceSpeedReceipt(request, reason: "selection-unconfirmed")); return
            }
            guard request.isCurrent, !Keyboard.userInteracted(since: started), codex.isActive, let bounds, let composer,
                  let focusedID = self.tracker.snapshot.focusedWindowID,
                  let matching = self.tracker.snapshot.taskWindow(matching: bounds), matching.id == focusedID,
                  let bar = self.bars[focusedID], bar.panel?.isVisible == true else {
                reply(VoiceSpeedReceipt(request, selected: selection, reason: "indicator-unavailable")); return
            }
            self.watcher.confirmVoiceSpeed(speed, composer: composer, title: request.chatTitle, model: selection)
            bar.view.setCurrentSelection(selection)
            bar.view.setCurrentSpeed(speed)
            reply(VoiceSpeedReceipt(request, result: status, selected: selection, displaySpeed: bar.view.displayedSpeed))
        }
    }

    private func changeSpeed(_ request: SpeedSwitcher.Request, from windowID: CGWindowID? = nil) {
        guard AX.isTrusted else { updateTrustStatus(prompt: true); return }
        guard let codex = tracker.codexApp else { return }
        watcher.clearVoiceReadback()
        let bar = actingBar(for: windowID)
        barViews.forEach { $0.setBusySpeed(true) } // One keyboard handoff at a time across the whole app, so every bar locks.
        bar?.showStatus(nil)
        watcher.setSuspended(true)
        raiseWindow(windowID, pid: codex.processIdentifier)
        speedSwitcher.change(request, codex: codex) { [weak self] result in
            guard let self else { return }
            defer { self.updater?.resumeIfIdle() }
            switch result {
            case .requested:
                break // Let the passive watcher draw Codex's actual speed.
            case .cancelled:
                break
            case .cancelledForTyping:
                bar?.showStatus("Speed change cancelled while typing", color: .systemOrange)
            case .failed(let reason):
                bar?.showStatus(reason, color: .systemOrange)
            }
            if !self.speedSwitcher.isBusy {
                self.barViews.forEach { $0.setBusySpeed(false) }
                self.watcher.setSuspended(false)
                self.watcher.refreshSoon()
            }
        }
    }

    private func changeEffort(to effort: String, from windowID: CGWindowID) {
        guard let modelID = bars[windowID]?.view.currentModelIdentifier else { return }
        changeEffort(.select(effort, modelID: modelID), from: windowID)
    }

    /// The slider and Agentic Mouse use the same pane discovery, focus handoff and configured shortcuts.
    private func changeEffort(_ request: ReasoningSwitcher.Request, from windowID: CGWindowID? = nil) {
        guard AX.isTrusted else { updateTrustStatus(prompt: true); return }
        guard let codex = tracker.codexApp else { return }
        let bar = actingBar(for: windowID)
        barViews.forEach { $0.setBusyReasoning(true) }
        bar?.showStatus(nil)
        watcher.setSuspended(true)
        raiseWindow(windowID, pid: codex.processIdentifier)
        reasoningSwitcher.change(request, allModels: allModels, codex: codex) { [weak self] result in
            guard let self else { return }
            defer { self.updater?.resumeIfIdle() }
            switch result {
            case .changed(let selection):
                bar?.setCurrentSelection(selection)
                self.watcher.refreshSoon()
            case .requested:
                self.watcher.refreshSoon() // Never verify: the bar assumes the keys worked and simply shows Codex's next label (Ethan, 2026-10-29, Claude session f9500cd2).
            case .cancelledForTyping:
                bar?.showStatus("Reasoning change cancelled while typing", color: .systemOrange)
                self.watcher.refreshSoon()
            case .cancelled:
                break
            case .failed(let reason):
                Log.info("reasoning change \(request) failed: \(reason)")
                bar?.showStatus(reason, color: .systemOrange)
                self.watcher.refreshSoon()
            }
            if !self.reasoningSwitcher.isBusy {
                self.barViews.forEach { $0.setBusyReasoning(false) }
                self.watcher.setSuspended(false)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count == 1, let url = urls.first, let action = MouseShortcut.action(for: url) else { return }
        switch action {
        case .speedUp:
            changeSpeed(.mouseCycle)
            return
        case .speedDown:
            changeSpeed(.mouseCycle)
            return
        case .speedCancel:
            speedSwitcher.cancelMouseCommands()
            return
        case .reasoningUp:
            changeEffort(.increase)
            return
        case .reasoningDown:
            changeEffort(.decrease)
            return
        case .reasoningCancel:
            reasoningSwitcher.cancelMouseCommands()
            return
        case .astraUltrafast: break
        }
        guard let model = MouseShortcut.astraUltrafastModel(in: allModels) else {
            actingBar(for: nil)?.showStatus("Astra Ultrafast is unavailable", color: .systemOrange)
            return
        }
        Log.info("mouse-shortcut request=astra-ultrafast")
        switchTo(model, enableUltrafast: true)
    }

    private func switchTo(_ model: CodexModel, enableUltrafast: Bool = false, from windowID: CGWindowID? = nil) {
        guard AX.isTrusted else {
            updateTrustStatus(prompt: true)
            return
        }
        guard let codex = tracker.codexApp else { return }
        let bar = actingBar(for: windowID)
        barViews.forEach { $0.setBusyModel(id: model.id) }
        bar?.showStatus(nil)
        watcher.setSuspended(true)
        raiseWindow(windowID, pid: codex.processIdentifier)
        switcher.switchModel(to: model, allModels: allModels, codex: codex, enableUltrafast: enableUltrafast) { [weak self] result in
            guard let self else { return }
            defer { self.updater?.resumeIfIdle() }
            self.barViews.forEach { $0.setBusyModel(id: nil) }
            switch result {
            case .switched(let selection), .alreadyCurrent(let selection):
                bar?.setCurrentSelection(selection)
                if enableUltrafast {
                    self.speedSwitcher.rememberSpeed(.ultrafast)
                    bar?.showStatus("Astra Ultrafast enabled", color: .systemBlue)
                }
                self.watcher.refreshSoon()
            case .requested:
                self.watcher.refreshSoon() // The ordinary switch ends at Return; do not fabricate a model highlight from the requested target.
            case .cancelledForTyping:
                // The switcher stops rather than send keys while real keys are going down.
                bar?.showStatus("Switch cancelled while typing", color: .systemOrange)
                self.watcher.refreshSoon()
            case .failed(let reason, let searchLeft?):
                // The model search could not be removed without risking the user's own
                // text, so tell them exactly what to delete; stays until the next switch.
                Log.info("switch to \(model.id) failed: \(reason)")
                bar?.showStatus("Switch failed. Remove \"\(searchLeft)\" from message box",
                                color: .systemRed, sticky: true)
                self.watcher.refreshSoon()
            case .failed(let reason, nil):
                Log.info("switch to \(model.id) failed: \(reason)")
                bar?.showStatus(enableUltrafast ? reason : "Failed to switch to \(model.displayName)", color: .systemRed)
                self.watcher.refreshSoon()
            }
            self.watcher.setSuspended(false)
        }
    }

    // Background "did not confirm" checks were removed at Ethan's request on 2026-10-29: "never verify, just send the thing
    // assuming it's working" (Claude session f9500cd2). Do not reintroduce confirmation reads or failure notices for sent actions.

    // MARK: - Accessibility permission

    private var lastTrusted: Bool?

    private func refreshArrowScroll() {
        arrowScroll.update(tracker.snapshot, available: lastTrusted == true && paneClickFocus.ownsCodexFocus,
                           visibleInput: composerOutline.visibleInput)
    }

    private func updateTrustStatus(prompt: Bool) {
        let trusted = AX.isTrusted
        defer { refreshArrowScroll() }
        if !trusted && prompt { AX.requestTrust() }
        guard trusted != lastTrusted else { return }
        lastTrusted = trusted
        if trusted {
            barViews.forEach { $0.showStatus(nil) }
            watcher.refreshSoon()
            offerClaudeSetupHint()
        } else {
            barViews.forEach(showAccessibilityStatus(on:))
        }
    }

    private func showAccessibilityStatus(on view: BarView) {
        view.showStatus("Allow Accessibility access to switch models", color: .systemOrange, sticky: true)
    }

    private func statusClicked() {
        guard !AX.isTrusted else { return }
        // Opens System Settings › Privacy & Security › Accessibility.
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Right-click menu

    func makeMenu(for windowID: CGWindowID, models: [CodexModel]) -> NSMenu {
        let menu = NSMenu()
        let identity = NSMenuItem(title: SettingsPage.Group.app.title, action: #selector(showToolbar(_:)), keyEquivalent: "")
        identity.target = self
        identity.representedObject = windowID
        menu.addItem(identity)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        settings.representedObject = windowID
        menu.addItem(settings)
        menu.addItem(.separator())

        // Models submenu: tick to show a model in the bar, untick to hide it.
        let modelsItem = NSMenuItem(title: "Models", action: nil, keyEquivalent: "")
        let modelsMenu = NSMenu()
        let hidden = Preferences.hiddenModelIDs
        for model in models where !model.hidden {
            let item = NSMenuItem(title: model.displayName, action: #selector(toggleModel(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = model.id
            item.state = hidden.contains(model.id) ? .off : .on
            modelsMenu.addItem(item)
        }
        modelsItem.submenu = modelsMenu
        menu.addItem(modelsItem)

        let refresh = NSMenuItem(title: SettingsRow.refresh.title, action: #selector(refreshFromMenu), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        let setup = NSMenuItem(title: SettingsRow.claude.title, action: #selector(setupClaude), keyEquivalent: "")
        setup.target = self
        menu.addItem(setup)
        let gemini = NSMenuItem(title: SettingsRow.gemini.title, action: #selector(setupGemini), keyEquivalent: "")
        gemini.target = self
        menu.addItem(gemini)
        menu.addItem(.separator())
        menu.addItem(composerOutline.menuItem())
        let clickFocus = NSMenuItem(title: SettingsRow.clickFocus.title, action: #selector(togglePaneClickFocus), keyEquivalent: "")
        clickFocus.target = self
        clickFocus.state = paneClickFocus.isEnabled ? .on : .off
        menu.addItem(clickFocus)
        let selection = NSMenuItem(title: SettingsRow.selectionReturn.title, action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for option in PaneClickFocus.SelectionReturn.allCases {
            let item = NSMenuItem(title: option.title, action: #selector(chooseSelectionReturn(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option.rawValue
            item.state = paneClickFocus.selectionReturn == option ? .on : .off
            choices.addItem(item)
        }
        selection.submenu = choices
        menu.addItem(selection)
        let scrolling = NSMenuItem(title: SettingsRow.scroll.title, action: #selector(toggleArrowScroll), keyEquivalent: "")
        scrolling.target = self
        scrolling.state = arrowScroll.enabled ? .on : .off
        menu.addItem(scrolling)

        menu.addItem(.separator())
        let check = NSMenuItem(title: SettingsRow.update.title, action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        check.isEnabled = updater?.canCheck ?? false
        menu.addItem(check)
        let checks = NSMenuItem(title: SettingsRow.checks.title, action: #selector(toggleUpdateChecks), keyEquivalent: "")
        checks.target = self
        checks.state = updater?.automaticChecks == true ? .on : .off
        menu.addItem(checks)
        let downloads = NSMenuItem(title: SettingsRow.downloads.title, action: #selector(toggleUpdateDownloads), keyEquivalent: "")
        downloads.target = self
        downloads.state = updater?.automaticDownloads == true ? .on : .off
        downloads.isEnabled = updater?.automaticChecks == true
        menu.addItem(downloads)
        menu.addItem(.separator())
        let login = NSMenuItem(title: SettingsRow.login.title, action: #selector(toggleLoginItem), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let quit = NSMenuItem(title: SettingsRow.quit.title, action: #selector(quit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    /// Shows the normal controls in the existing toolbar that opened this menu. — GPT-6.1 Sol
    @objc private func showToolbar(_ sender: NSMenuItem) {
        revealToolbar(visibleToolbarPanel(for: sender.representedObject as? CGWindowID))
    }

    private var settingsToolbar: BarPanel? {
        guard let settingsBar, let id = bars.first(where: { $0.value === settingsBar })?.key else { return nil }
        return visibleToolbarPanel(for: id)
    }

    private func revealToolbar(_ panel: BarPanel?) {
        guard let panel else {
            Log.info("toolbar-show result=unavailable")
            return
        }
        panel.orderFrontRegardless()
        Log.info("toolbar-show panel=\(panel.windowNumber) visible=\(panel.isVisible)")
    }

    private func visibleToolbarPanel(for windowID: CGWindowID?) -> BarPanel? {
        guard let windowID,
              tracker.snapshot.shouldShowToolbar,
              tracker.snapshot.taskWindows.contains(where: { $0.id == windowID && !$0.isMostlyCovered }),
              let panel = bars[windowID]?.panel, panel.isVisible else { return nil }
        return panel
    }

    @objc private func toggleModel(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        setModel(id, isShown: Preferences.hiddenModelIDs.contains(id))
    }

    private func setModel(_ id: String, isShown: Bool) {
        guard allModels.contains(where: { $0.id == id && !$0.hidden }) else { return }
        var hidden = Preferences.hiddenModelIDs
        if isShown { hidden.remove(id) } else { hidden.insert(id) }
        Preferences.hiddenModelIDs = hidden
        Preferences.publishModelDefaults(models: allModels)
        refreshSettings()
        barViews.forEach { $0.setModels(visibleModels) }
        layout(for: tracker.snapshot)
    }

    @objc private func refreshFromMenu() { refreshModels() }

    private func offerClaudeSetupHint() {
        let key = "didOfferClaudeSetup"
        guard AX.isTrusted, !UserDefaults.standard.bool(forKey: key) else { return }
        if AppSetup.claudeBridgeConfigured {
            UserDefaults.standard.set(true, forKey: key)
            return
        }
        guard let id = tracker.snapshot.focusedWindowID,
              let bar = bars[id], bar.panel?.isVisible == true else { return }
        UserDefaults.standard.set(true, forKey: key)
        bar.view.showStatus("Right-click the bar for Claude and Gemini setup help")
    }

    @MainActor @objc private func setupGemini() {
        if !AppSetup.claudeBridgeConfigured {
            AppSetup.showClaudeSetupResult(.ready) { self.runClaudeSetup(install: true) }
        } else {
            AppSetup.showGeminiSetup(listed: allModels.contains { $0.id.hasPrefix("gemini-") && !$0.hidden })
        }
    }

    @MainActor @objc private func setupClaude() {
        if let result = deferredClaudeSetupResult {
            deferredClaudeSetupResult = nil
            AppSetup.showClaudeSetupResult(result) { runClaudeSetup(install: true) }
        } else {
            runClaudeSetup(install: false)
        }
    }

    @MainActor
    private func runClaudeSetup(install: Bool, automatic: Bool = false) {
        guard !hasClaudeSetupInProgress else { return }
        hasClaudeSetupInProgress = true
        refreshSettings()
        let requestedAt = ProcessInfo.processInfo.systemUptime
        AppSetup.setupClaude(install: install, automatic: automatic) { [weak self] result in
            guard let self else { return }
            self.hasClaudeSetupInProgress = false
            self.refreshSettings()
            if automatic {
                if result == .installed || result == .updatedModels {
                    self.refreshModels(forceAppServer: true)
                    self.barViews.forEach { $0.showStatus("Reopen Codex once to load Claude and Gemini") }
                } else if result == .failed || result == .missingPayload {
                    self.deferredClaudeSetupResult = result
                }
                return
            }
            let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard !Keyboard.userInteracted(since: requestedAt), let foreground,
                  foreground == ProcessInfo.processInfo.processIdentifier
                    || foreground == self.tracker.codexApp?.processIdentifier else {
                self.deferredClaudeSetupResult = result
                return
            }
            AppSetup.showClaudeSetupResult(result) { self.runClaudeSetup(install: true) }
        }
    }

    @objc private func checkForUpdates() { updater?.checkForUpdates() }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showToolbar(_:)): return visibleToolbarPanel(for: item.representedObject as? CGWindowID) != nil
        case #selector(showSettings): return !switcher.isBusy && !reasoningSwitcher.isBusy && !speedSwitcher.isBusy
        case #selector(setupClaude), #selector(setupGemini): return !hasClaudeSetupInProgress
        case #selector(checkForUpdates): return updater?.canCheck ?? false
        case #selector(toggleUpdateChecks): return updater != nil
        case #selector(toggleUpdateDownloads): return updater?.automaticChecks == true
        case #selector(chooseSelectionReturn(_:)): return paneClickFocus.ownsCodexFocus && paneClickFocus.isEnabled
        case #selector(togglePaneClickFocus), #selector(toggleArrowScroll): return paneClickFocus.ownsCodexFocus
        default: return true
        }
    }
    @objc private func toggleUpdateChecks() {
        guard let updater else { return }
        updater.automaticChecks.toggle()
        refreshSettings()
    }
    @objc private func toggleUpdateDownloads() {
        guard let updater else { return }
        updater.automaticDownloads.toggle()
        refreshSettings()
    }

    @objc private func toggleArrowScroll() { setArrowScroll(!arrowScroll.enabled) }

    private func setArrowScroll(_ enabled: Bool) {
        arrowScroll.enabled = enabled
        refreshArrowScroll()
        refreshSettings()
    }

    @objc private func chooseSelectionReturn(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String, let choice = PaneClickFocus.SelectionReturn(rawValue: key) else { return }
        paneClickFocus.setSelectionReturn(choice)
        refreshSettings()
    }

    @objc private func togglePaneClickFocus() {
        paneClickFocus.setEnabled(!paneClickFocus.isEnabled)
        refreshSettings()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Settings

    /// Ethan's small left cog opens one normal window; it never enters a model, speed, focus or Send path. — GPT-6.1 Sol
    @objc private func showSettings(_ item: NSMenuItem) {
        openSettings(from: item.representedObject as? CGWindowID)
    }

    private func openSettings(from windowID: CGWindowID?) {
        guard !switcher.isBusy, !reasoningSwitcher.isBusy, !speedSwitcher.isBusy else { return }
        MainActor.assumeIsolated {
            if let windowID { settingsBar = bars[windowID] }
            if settingsWindow == nil {
                let settings = ModelBarSettingsModel(read: { [weak self] in self?.settingsSnapshot() ?? .init() },
                    perform: { [weak self] action in try self?.performSettingsAction(action) })
                settingsWindow = ModelBarSettingsWindowController(settings: settings)
                settingsDefaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                    object: nil, queue: .main) { [weak self] _ in self?.refreshSettings() }
            }
            // The accessory can keep the keyboard after its last window closes.
            // Hand back activation once, only for the same visible window. Never
            // raise a window, pick a composer or move a caret. Found and fixed by GPT-6.3 Astra.
            if let windowID {
                settingsWindow?.returnOnClose = nil
                if let app = NSWorkspace.shared.frontmostApplication,
                   tracker.snapshot.matchesSettingsOrigin(pid: app.processIdentifier, windowID: windowID) {
                    settingsWindow?.returnOnClose = { [weak self] in
                        guard let self, !app.isTerminated,
                              self.tracker.snapshot.matchesSettingsOrigin(pid: app.processIdentifier, windowID: windowID),
                              CodexWindowTracker.windowExists(windowID) else { return }
                        let accepted = app.activate(options: [])
                        Log.info("settings-window return-requested=\(accepted)")
                    }
                }
            }
            settingsWindow?.open()
        }
    }

    /// AppKit and catalogue callbacks already run on the main thread; retain their synchronous delivery. — GPT-6.1 Sol
    private func refreshSettings() {
        MainActor.assumeIsolated { settingsWindow?.settings.refresh() }
    }

    private func settingsSnapshot() -> ModelBarSettingsSnapshot {
        ModelBarSettingsSnapshot(models: allModels, hiddenModelIDs: Preferences.hiddenModelIDs,
            outline: composerOutline.style, checksAutomatically: updater?.automaticChecks ?? false,
            downloadsAutomatically: updater?.automaticDownloads ?? false, canCheckForUpdates: updater?.canCheck ?? false,
            hasUpdater: updater != nil, hasSetupInProgress: hasClaudeSetupInProgress,
            opensAtLogin: SMAppService.mainApp.status == .enabled, focusesInputOnChatClick: paneClickFocus.isEnabled,
            hasPaneClickFocus: paneClickFocus.ownsCodexFocus, selectionReturn: paneClickFocus.selectionReturn,
            canShowToolbar: settingsToolbar != nil, arrowScroll: arrowScroll.enabled,
            followsPointer: arrowScroll.followsPointer,
            fasterArrowHolds: arrowScroll.tiersEnabled, accelerateArrowHolds: arrowScroll.accelerates)
    }

    /// Both entry points change their existing owner, then read back the confirmed value. — GPT-6.1 Sol
    @MainActor private func performSettingsAction(_ action: ModelBarSettingsAction) throws {
        switch action {
        case let .showModel(id, shown): setModel(id, isShown: shown)
        case .refreshModels: refreshModels()
        case .setupClaude: setupClaude()
        case .setupGemini: setupGemini()
        case let .showOutline(shown): composerOutline.change { $0.isShown = shown }
        case let .outlineColor(color): composerOutline.change { $0.color = color }
        case let .outlineThickness(thickness): composerOutline.change { $0.thickness = thickness }
        case let .outlineGlow(glows): composerOutline.change { $0.glows = glows }
        case .checkForUpdates: checkForUpdates()
        case let .automaticChecks(enabled): updater?.automaticChecks = enabled
        case let .automaticDownloads(enabled): updater?.automaticDownloads = enabled
        case let .openAtLogin(enabled): try setLoginItem(enabled)
        case .showToolbar: revealToolbar(settingsToolbar)
        case .quit: quit()
        case let .selectionReturn(choice): paneClickFocus.setSelectionReturn(choice)
        case let .focusInputOnChatClick(enabled): paneClickFocus.setEnabled(enabled)
        case let .arrowScroll(enabled): setArrowScroll(enabled)
        case let .followsPointer(enabled):
            arrowScroll.followsPointer = enabled
            refreshArrowScroll()
        case let .fasterArrowHolds(enabled):
            arrowScroll.tiersEnabled = enabled
            refreshArrowScroll()
        case let .accelerateArrowHolds(enabled):
            arrowScroll.accelerates = enabled
            refreshArrowScroll()
        }
    }

    /// Native menu shortcuts remain inside Model Bar; Codex keeps its own menu and bindings. — GPT-6.1 Sol
    private func configureSettingsMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: AppInfo.displayName)
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: SettingsRow.quit.title, action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appItem.submenu = appMenu
        main.addItem(appItem)
        NSApp.mainMenu = main
    }

    // MARK: - Login item

    /// Registers "Open at login" once, on the very first launch, so the bar is simply
    /// there whenever Codex is. The user can turn it off from the right-click menu,
    /// and we never re-enable it after that.
    private func registerLoginItemOnFirstLaunch() {
        let key = "didOfferLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        // Only for the installed app bundle, not `swift run` development builds.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        try? SMAppService.mainApp.register()
    }

    @objc private func toggleLoginItem() {
        do { try setLoginItem(SMAppService.mainApp.status != .enabled) }
        catch { Log.info("login item toggle failed: \(error)") }
    }

    private func setLoginItem(_ enabled: Bool) throws {
        if enabled != (SMAppService.mainApp.status == .enabled) {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        }
        refreshSettings()
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
