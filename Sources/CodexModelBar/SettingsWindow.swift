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

/// A normal, reusable key window is separate from the non-activating model bar. Opening it never borrows a Codex composer. — GPT-6.1 Sol
@MainActor final class ModelBarSettingsWindowController: NSWindowController, NSWindowDelegate {
    let settings: ModelBarSettingsModel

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

    func windowDidBecomeKey(_ notification: Notification) { settings.refresh() }
}

/// Close only this settings window for Command-W or Escape; never forward those keys to Codex. — GPT-6.1 Sol
private final class ModelBarSettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

/// Native sidebar and forms expose only controls already owned by Model Bar. — GPT-6.1 Sol
private struct ModelBarSettingsView: View {
    @ObservedObject var settings: ModelBarSettingsModel
    @State private var section: Section? = .general

    var body: some View {
        HStack(spacing: 0) {
            List(Section.allCases, selection: $section) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .listStyle(.sidebar)
            .frame(width: 170)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text((section ?? .general).title).font(.title2.weight(.semibold))
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)
                Form {
                    switch section ?? .general {
                    case .general: general
                    case .models: models
                    case .appearance: appearance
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

    private var general: some View {
        Group {
            SwiftUI.Section {
                Toggle("Open at login", isOn: binding(\.opensAtLogin, action: ModelBarSettingsAction.openAtLogin))
                Toggle("Click chat to focus its composer", isOn: binding(\.focusesInputOnChatClick, action: ModelBarSettingsAction.focusInputOnChatClick))
                    .disabled(!settings.snapshot.hasPaneClickFocus) // Off while the old helper or another Model Bar copy owns Codex focus.
                Toggle(ArrowScroll.title, isOn: binding(\.arrowScroll, action: ModelBarSettingsAction.arrowScroll))
                    .disabled(!settings.snapshot.hasPaneClickFocus)
                    .help("Tap to scroll a little or hold to keep scrolling. One ⌘ key keeps its usual shortcuts.")
                Toggle("Scroll under the pointer", isOn: binding(\.followsPointer, action: ModelBarSettingsAction.followsPointer))
                    .disabled(!settings.snapshot.hasPaneClickFocus || !settings.snapshot.arrowScroll)
                    .help("Point at a chat or browser and scroll in any direction without clicking. Turn off to scroll the focused chat with ↑ or ↓.")
                Toggle("Scroll faster as you hold the arrow", isOn: binding(\.accelerateArrowHolds, action: ModelBarSettingsAction.accelerateArrowHolds))
                    .disabled(!settings.snapshot.hasPaneClickFocus || !settings.snapshot.arrowScroll)
                    .help("After a short hold, scrolling gradually speeds up to 9×. Release the arrow to stop.")
                Toggle("Scroll faster on repeated presses", isOn: binding(\.fasterArrowHolds, action: ModelBarSettingsAction.fasterArrowHolds))
                    .disabled(!settings.snapshot.hasPaneClickFocus || !settings.snapshot.arrowScroll)
                    .help("Keep both ⌘ keys down. Briefly lift and hold the arrow again to go one step faster, up to 9×. Pause or change direction to start over.")
            }
            SwiftUI.Section("Updates") {
                Toggle("Check for updates automatically", isOn: binding(\.checksAutomatically, action: ModelBarSettingsAction.automaticChecks))
                    .disabled(!settings.snapshot.hasUpdater)
                Toggle("Download updates automatically", isOn: binding(\.downloadsAutomatically, action: ModelBarSettingsAction.automaticDownloads))
                    .disabled(!settings.snapshot.hasUpdater || !settings.snapshot.checksAutomatically)
                Button("Check for updates…") { settings.send(.checkForUpdates) }
                    .disabled(!settings.snapshot.canCheckForUpdates)
            }
            SwiftUI.Section {
                Text("\(AppInfo.displayName) \(AppInfo.version)")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var models: some View {
        Group {
            SwiftUI.Section("Show in bar") {
                ForEach(settings.snapshot.models.filter { !$0.hidden }, id: \.id) { model in
                    Toggle(model.displayName, isOn: Binding(
                        get: { !settings.snapshot.hiddenModelIDs.contains(model.id) },
                        set: { settings.send(.showModel(model.id, $0)) }))
                }
            }
            SwiftUI.Section {
                Button("Refresh models") { settings.send(.refreshModels) }
                Button("Set up Claude…") { settings.send(.setupClaude) }.disabled(settings.snapshot.hasSetupInProgress)
                Button("Set up Gemini…") { settings.send(.setupGemini) }.disabled(settings.snapshot.hasSetupInProgress)
            }
        }
    }

    private var appearance: some View {
        SwiftUI.Section("Composer outline") {
            Toggle("Show", isOn: binding(\.outline.isShown, action: ModelBarSettingsAction.showOutline))
            Picker("Colour", selection: binding(\.outline.color, action: ModelBarSettingsAction.outlineColor)) {
                ForEach(ComposerOutlineStyle.Color.allCases, id: \.self) { color in
                    Text(color.title).tag(color)
                }
            }
            Picker("Thickness", selection: binding(\.outline.thickness, action: ModelBarSettingsAction.outlineThickness)) {
                ForEach(ComposerOutlineStyle.Thickness.allCases, id: \.self) { thickness in
                    Text(thickness.title).tag(thickness)
                }
            }
            Toggle("Glow", isOn: binding(\.outline.glows, action: ModelBarSettingsAction.outlineGlow))
        }
    }

    private func binding<Value>(_ keyPath: KeyPath<ModelBarSettingsSnapshot, Value>,
                                action: @escaping (Value) -> ModelBarSettingsAction) -> Binding<Value> {
        Binding(get: { settings.snapshot[keyPath: keyPath] }, set: { settings.send(action($0)) })
    }

    private enum Section: String, CaseIterable, Identifiable {
        case general, models, appearance
        var id: String { rawValue }
        var title: String { switch self { case .general: "General"; case .models: "Models"; case .appearance: "Appearance" } }
        var symbol: String { switch self { case .general: "gearshape"; case .models: "square.grid.2x2"; case .appearance: "paintpalette" } }
    }
}
