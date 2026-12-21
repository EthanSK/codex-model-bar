import CodexNativeControls
import AppKit
import SwiftUI
import CodexModelBarCore

/// The settings window reads the existing owners and sends explicit edits back to them. It owns no second preference store. — GPT-6.1 Sol
struct ModelBarSettingsSnapshot: Equatable {
    var models: [CodexModel] = []
    var hiddenModelIDs: Set<String> = []
    var outline = ComposerOutlineStyle()
    var checksAutomatically = false
    var downloadsAutomatically = false
    var canCheckForUpdates = false
    var hasUpdater = false
    var hasSetupInProgress = false
    var opensAtLogin = false
    var focusesInputOnChatClick = false
    var hasPaneClickFocus = false
    var selectionReturn = PaneClickFocus.SelectionReturn.initial
    var canShowToolbar = false
    var arrowScroll = true
    var followsPointer = true
    var fasterArrowHolds = true
    var accelerateArrowHolds = true
}

/// Settings actions deliberately exclude model selection, speed changes, draft editing and Send. — GPT-6.1 Sol
enum ModelBarSettingsAction: Equatable {
    case showModel(String, Bool)
    case refreshModels, setupClaude, setupGemini
    case arrowScroll(Bool), fasterArrowHolds(Bool), accelerateArrowHolds(Bool)
    case followsPointer(Bool)
    case selectionReturn(PaneClickFocus.SelectionReturn)
    case showToolbar, quit
    case showOutline(Bool), outlineColor(ComposerOutlineStyle.Color)
    case outlineThickness(ComposerOutlineStyle.Thickness), outlineGlow(Bool)
    case checkForUpdates, automaticChecks(Bool), automaticDownloads(Bool), openAtLogin(Bool), focusInputOnChatClick(Bool)
}

/// One observable reading feeds the window; menu edits and catalogue refreshes publish the same owners' new values. — GPT-6.1 Sol
@MainActor final class ModelBarSettingsModel: ObservableObject {
    @Published private(set) var snapshot = ModelBarSettingsSnapshot()
    @Published private(set) var errorMessage: String?
    let read: @MainActor () -> ModelBarSettingsSnapshot
    let perform: @MainActor (ModelBarSettingsAction) throws -> Void

    init(read: @escaping @MainActor () -> ModelBarSettingsSnapshot,
         perform: @escaping @MainActor (ModelBarSettingsAction) throws -> Void) {
        self.read = read
        self.perform = perform
        refresh()
    }

    func refresh() {
        let next = read()
        if next != snapshot { snapshot = next }
    }

    func send(_ action: ModelBarSettingsAction) {
        do { try perform(action); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
        refresh()
    }
}

extension CodexWindowTracker.Snapshot {
    func matchesSettingsOrigin(pid: pid_t, windowID: CGWindowID) -> Bool {
        shouldShowToolbar && codexPID == pid && focusedWindowID == windowID
            && taskWindows.contains { $0.id == windowID && !$0.isMostlyCovered }
    }
}

/// A normal, reusable key window is separate from the non-activating model bar. Opening it never borrows a Codex composer. — GPT-6.1 Sol
@MainActor final class ModelBarSettingsWindowController: NSWindowController, NSWindowDelegate {
    let settings: ModelBarSettingsModel
    var returnOnClose: (() -> Void)?

    init(settings: ModelBarSettingsModel, autosaveName: String? = "ModelBarSettingsWindow") {
        self.settings = settings
        let window = ModelBarSettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 730, height: 490),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Settings"
        window.identifier = NSUserInterfaceItemIdentifier("modelBarSettings")
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 410)
        window.contentViewController = NSHostingController(rootView: ModelBarSettingsView(settings: settings))
        window.setContentSize(NSSize(width: 730, height: 490))
        if let autosaveName {
            let restored = window.setFrameUsingName(autosaveName)
            window.setFrameAutosaveName(autosaveName)
            if !restored { window.center() }
        }
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func open() {
        settings.refresh()
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Log.info("settings-window opened window=\(window.windowNumber)")
    }

    func windowDidMiniaturize(_ notification: Notification) { returnOnClose = nil }

    func windowWillClose(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        finishClose(stillOwnsFocus: NSApp.isActive && NSApp.modalWindow == nil
            && (NSApp.keyWindow == nil || NSApp.keyWindow === window)
            && NSWorkspace.shared.frontmostApplication == NSRunningApplication.current)
    }

    func finishClose(stillOwnsFocus: Bool) {
        let action = returnOnClose
        returnOnClose = nil
        if stillOwnsFocus { action?() }
    }

    func windowDidBecomeKey(_ notification: Notification) { settings.refresh() }
}

/// Close only this settings window for Command-W or Escape; never forward those keys to Codex. — GPT-6.1 Sol
private final class ModelBarSettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Dvorak–QWERTY ⌘ swaps W and comma when Command is held. Read the
        // shortcut character so ⌘W closes Settings and ⌘, stays available.
        // Found and fixed by GPT-6.3 Astra.
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.characters?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

extension PaneClickFocus.SelectionReturn {
    var title: String {
        guard let delay else { return "Keep text selected" }
        return delay == 1 ? "Focus after 1 second" : "Focus after \(delay.formatted()) seconds"
    }

    var detail: String {
        guard let idleDelay else { return "Click the input when you’re ready to type." }
        return "You have \(idleDelay.formatted()) seconds to start dictating when Agent Flow is idle. Pausing Agent Flow leaves text selected."
    }
}

/// Every toolbar menu command belongs in Settings. The window renders these rows directly,
/// including all dynamic models and picker choices. SettingsWindowTests checks the real menu. — GPT-6.3 Astra
enum SettingsPage: CaseIterable, Identifiable {
    case general, models, focus
    var id: Self { self }
    var title: String { switch self { case .general: "General"; case .models: "Models"; case .focus: "Focus & outline" } }
    var symbol: String { switch self { case .general: "gearshape"; case .models: "square.grid.2x2"; case .focus: "text.cursor" } }

    enum Group: CaseIterable, Identifiable {
        case general, updates, app, models, setup, focus, outline
        var id: Self { self }
        var page: SettingsPage {
            switch self {
            case .general, .updates, .app: .general
            case .models, .setup: .models
            case .focus, .outline: .focus
            }
        }
        var title: String {
            switch self {
            case .updates: "Updates"
            case .app: "\(AppInfo.displayName) \(AppInfo.version)"
            case .models: "Show in bar"
            case .focus: "Composer focus"
            case .outline: "Composer outline"
            default: ""
            }
        }
    }

    var groups: [Group] { Group.allCases.filter { $0.page == self } }
}

/// The same titles identify native controls in the right-click menu. — GPT-6.3 Astra
enum SettingsRow: Hashable {
    case login, scroll, pointer, acceleration, repeated, checks, downloads, update, showToolbar, quit
    case model(id: String, title: String), refresh, claude, gemini
    case clickFocus, selectionReturn, outline, color, thickness, glow

    var title: String {
        switch self {
        case .login: "Open at login"
        case .scroll: ArrowScroll.title
        case .pointer: "Scroll under the pointer"
        case .acceleration: "Scroll faster as you hold the arrow"
        case .repeated: "Scroll faster on repeated presses"
        case .checks: "Check for updates automatically"
        case .downloads: "Download updates automatically"
        case .update: "Check for updates…"
        case .showToolbar: "Show toolbar"
        case .quit: "Quit \(AppInfo.displayName)"
        case .model(_, let title): title
        case .refresh: "Refresh models"
        case .claude: "Set up Claude…"
        case .gemini: "Set up Gemini…"
        case .clickFocus: "Click chat to focus its composer"
        case .selectionReturn: "After selecting text"
        case .outline: "Show"
        case .color: "Colour"
        case .thickness: "Thickness"
        case .glow: "Glow"
        }
    }
}

extension ModelBarSettingsSnapshot {
    func rows(in group: SettingsPage.Group) -> [SettingsRow] {
        switch group {
        case .general: [.login, .scroll, .pointer, .acceleration, .repeated]
        case .updates: [.checks, .downloads, .update]
        case .app: [.showToolbar, .quit]
        case .models: models.filter { !$0.hidden }.map { .model(id: $0.id, title: $0.displayName) }
        case .setup: [.refresh, .claude, .gemini]
        case .focus: [.clickFocus, .selectionReturn]
        case .outline: [.outline, .color, .thickness, .glow]
        }
    }
}

/// Native sidebar and forms expose only controls already owned by Model Bar. — GPT-6.1 Sol
struct ModelBarSettingsView: View {
    @ObservedObject var settings: ModelBarSettingsModel
    @State private var section: SettingsPage?

    init(settings: ModelBarSettingsModel, initialPage: SettingsPage = .general) {
        self.settings = settings
        _section = State(initialValue: initialPage)
    }

    var body: some View {
        HStack(spacing: 0) {
            List(SettingsPage.allCases, selection: $section) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .listStyle(.sidebar)
            .frame(width: 170)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text((section ?? .general).title).font(.title2.weight(.semibold))
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)
                Form {
                    ForEach((section ?? .general).groups) { group in
                        SwiftUI.Section {
                            ForEach(settings.snapshot.rows(in: group), id: \.self) { item in
                                row(item)
                            }
                        } header: {
                            if !group.title.isEmpty { Text(group.title) }
                        }
                    }
                    if let error = settings.errorMessage {
                        Text(error).foregroundStyle(.red).textSelection(.enabled)
                    }
                }
                .formStyle(.grouped)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 600, minHeight: 370)
    }

    @ViewBuilder private func row(_ item: SettingsRow) -> some View {
        let state = settings.snapshot
        switch item {
        case .login:
            Toggle(item.title, isOn: binding(\.opensAtLogin, action: ModelBarSettingsAction.openAtLogin))
        case .clickFocus:
            Toggle(item.title, isOn: binding(\.focusesInputOnChatClick, action: ModelBarSettingsAction.focusInputOnChatClick))
                .disabled(!state.hasPaneClickFocus)
        case .selectionReturn:
            VStack(alignment: .leading, spacing: 5) {
                Picker(item.title, selection: binding(\.selectionReturn, action: ModelBarSettingsAction.selectionReturn)) {
                    ForEach(PaneClickFocus.SelectionReturn.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text(state.selectionReturn.detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(!state.hasPaneClickFocus || !state.focusesInputOnChatClick)
        case .scroll:
            Toggle(item.title, isOn: binding(\.arrowScroll, action: ModelBarSettingsAction.arrowScroll))
                .disabled(!state.hasPaneClickFocus)
                .help("Tap to scroll a little or hold to keep scrolling. One ⌘ key keeps its usual shortcuts.")
        case .pointer:
            Toggle(item.title, isOn: binding(\.followsPointer, action: ModelBarSettingsAction.followsPointer))
                .disabled(!state.hasPaneClickFocus || !state.arrowScroll)
                .help("Point at a chat or browser and scroll in any direction without clicking. Turn off to scroll the focused chat with ↑ or ↓.")
        case .acceleration:
            Toggle(item.title, isOn: binding(\.accelerateArrowHolds, action: ModelBarSettingsAction.accelerateArrowHolds))
                .disabled(!state.hasPaneClickFocus || !state.arrowScroll)
                .help("Scrolling speeds up as soon as you hold the arrow. Release the arrow to stop.")
        case .repeated:
            Toggle(item.title, isOn: binding(\.fasterArrowHolds, action: ModelBarSettingsAction.fasterArrowHolds))
                .disabled(!state.hasPaneClickFocus || !state.arrowScroll)
                .help("Keep both ⌘ keys down. Briefly lift and hold the arrow again to go one step faster. Pause or change direction to start over.")
        case .checks:
            Toggle(item.title, isOn: binding(\.checksAutomatically, action: ModelBarSettingsAction.automaticChecks))
                .disabled(!state.hasUpdater)
        case .downloads:
            Toggle(item.title, isOn: binding(\.downloadsAutomatically, action: ModelBarSettingsAction.automaticDownloads))
                .disabled(!state.hasUpdater || !state.checksAutomatically)
        case .update:
            Button(item.title) { settings.send(.checkForUpdates) }.disabled(!state.canCheckForUpdates)
        case .showToolbar:
            Button(item.title) { settings.send(.showToolbar) }.disabled(!state.canShowToolbar)
        case .quit:
            Button(item.title) { settings.send(.quit) }
        case .model(let id, _):
            Toggle(item.title, isOn: Binding(get: { !settings.snapshot.hiddenModelIDs.contains(id) },
                                             set: { settings.send(.showModel(id, $0)) }))
        case .refresh:
            Button(item.title) { settings.send(.refreshModels) }
        case .claude:
            Button(item.title) { settings.send(.setupClaude) }.disabled(state.hasSetupInProgress)
        case .gemini:
            Button(item.title) { settings.send(.setupGemini) }.disabled(state.hasSetupInProgress)
        case .outline:
            Toggle(item.title, isOn: binding(\.outline.isShown, action: ModelBarSettingsAction.showOutline))
        case .color:
            Picker(item.title, selection: binding(\.outline.color, action: ModelBarSettingsAction.outlineColor)) {
                ForEach(ComposerOutlineStyle.Color.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        case .thickness:
            Picker(item.title, selection: binding(\.outline.thickness, action: ModelBarSettingsAction.outlineThickness)) {
                ForEach(ComposerOutlineStyle.Thickness.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        case .glow:
            Toggle(item.title, isOn: binding(\.outline.glows, action: ModelBarSettingsAction.outlineGlow))
        }
    }

    private func binding<Value>(_ keyPath: KeyPath<ModelBarSettingsSnapshot, Value>,
                                action: @escaping (Value) -> ModelBarSettingsAction) -> Binding<Value> {
        Binding(get: { settings.snapshot[keyPath: keyPath] }, set: { settings.send(action($0)) })
    }
}
