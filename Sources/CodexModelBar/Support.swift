import Foundation
import Darwin
import os
import CodexModelBarCore

/// App identity constants shared across files.
enum AppInfo {
    static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Codex Model Bar"
    }

    /// Bundle identifier of the Codex desktop app. The current build ships as
    /// "ChatGPT.app" but keeps the historical `com.openai.codex` identifier.
    static let codexBundleID = "com.openai.codex"

    static let agentFlowBundleID = "com.ethansk.VoiceInkPlusPlus" // Agent Flow retains its earlier VoiceInk++ bundle identity.

    /// Our own marketing version, read from Info.plist when running as an app
    /// bundle (falls back for `swift run` during development).
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

/// Tiny wrapper over unified logging so problems can be inspected with:
///   log stream --predicate 'subsystem == "com.ethansk.codex-model-bar"'
enum Log {
    private static var lastResourceSample = -Double.infinity
    private static let logger = Logger(subsystem: "com.ethansk.codex-model-bar", category: "app")
    private static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Codex Model Bar")
    private static let file = DiagnosticLog(url: directory.appendingPathComponent("diagnostic.log"))
    private(set) static var selection: SelectionTrace?

    static func startSelectionTrace() {
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return }
        let trace = SelectionTrace(directory: directory, build: build)
        guard let deadline = trace.deadline else { return }
        selection = trace
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + deadline.timeIntervalSinceNow) { trace.check() }
    }

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        // Tests share this file with the running app; keep their attempts
        // distinguishable instead of counting synthetic cancellations as usage.
        file.append("pid=\(ProcessInfo.processInfo.processIdentifier) \(message)")
    }

    /// Uses the existing main-thread catalogue timer; sampling never scans Codex's UI.
    static func resourcesIfNeeded() {
        selection?.check()
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastResourceSample >= 60 else { return }
        lastResourceSample = now
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { info("resources sample-unavailable code=\(result)"); return }
        info("resources pid=\(getpid()) footprint-bytes=\(usage.ri_phys_footprint) peak-footprint-bytes=\(usage.ri_lifetime_max_phys_footprint) resident-bytes=\(usage.ri_resident_size) cpu-ns=\(usage.ri_user_time + usage.ri_system_time)")
    }
}

/// User preferences, stored in the app's standard UserDefaults domain.
enum Preferences {
    private static let hiddenKey = "hiddenModelIDs"
    private static let outlineShownKey = "composerOutlineShown"
    private static let outlineColorKey = "composerOutlineColor"
    private static let outlineThicknessKey = "composerOutlineThickness"
    private static let outlineGlowKey = "composerOutlineGlow"
    static let modelDefaults: ModelDefaults = {
        guard let url = Bundle.main.url(forResource: "model-defaults", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? ModelDefaults.read(data) else { return ModelDefaults() }
        return value
    }()

    static func hiddenModelIDs(in defaults: UserDefaults, factory: ModelDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: hiddenKey) ?? factory.hiddenModelIDs)
    }

    /// Model ids the user unticked in the right-click Models menu.
    static var hiddenModelIDs: Set<String> {
        get { hiddenModelIDs(in: .standard, factory: modelDefaults) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: hiddenKey) }
    }

    private static let selectionReturnKey = "composerSelectionReturn"

    static func selectionReturn(in defaults: UserDefaults) -> PaneClickFocus.SelectionReturn {
        defaults.string(forKey: selectionReturnKey).flatMap(PaneClickFocus.SelectionReturn.init(rawValue:)) ?? .initial
    }

    static func saveSelectionReturn(_ choice: PaneClickFocus.SelectionReturn, in defaults: UserDefaults) {
        defaults.set(choice.rawValue, forKey: selectionReturnKey)
    }

    /// The composer outline's look from the right-click menu; an unset choice keeps its default. — Claude Opus 5.5
    static func composerOutline(in defaults: UserDefaults) -> ComposerOutlineStyle {
        let standard = ComposerOutlineStyle()
        return ComposerOutlineStyle(
            isShown: defaults.object(forKey: outlineShownKey) as? Bool ?? standard.isShown,
            color: defaults.string(forKey: outlineColorKey).flatMap(ComposerOutlineStyle.Color.init(rawValue:)) ?? standard.color,
            thickness: defaults.string(forKey: outlineThicknessKey).flatMap(ComposerOutlineStyle.Thickness.init(rawValue:)) ?? standard.thickness,
            glows: defaults.object(forKey: outlineGlowKey) as? Bool ?? standard.glows)
    }

    static func saveComposerOutline(_ style: ComposerOutlineStyle, in defaults: UserDefaults) {
        defaults.set(style.isShown, forKey: outlineShownKey)
        defaults.set(style.color.rawValue, forKey: outlineColorKey)
        defaults.set(style.thickness.rawValue, forKey: outlineThicknessKey)
        defaults.set(style.glows, forKey: outlineGlowKey)
    }

    static func snapshotModelDefaults(models: [CodexModel], defaults: UserDefaults = .standard) -> ModelDefaults {
        let hidden = hiddenModelIDs(in: defaults, factory: modelDefaults)
            .union(models.filter(\.hidden).map(\.id))
        return ModelDefaults(hiddenModelIDs: Array(hidden), modelOrder: models.map(\.id))
    }

    /// Opt-in maintainer export. Ordinary installations have no source destination.
    static func publishModelDefaults(models: [CodexModel], defaults: UserDefaults = .standard) {
        guard let path = defaults.string(forKey: "maintainerModelDefaultsPath") else { return }
        let url = URL(fileURLWithPath: path)
        do {
            let before = try Data(contentsOf: url)
            _ = try ModelDefaults.read(before) // Refuse unknown schemas/fields instead of overwriting them.
            let profile = snapshotModelDefaults(models: models, defaults: defaults)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let next = try encoder.encode(profile)
            guard try Data(contentsOf: url) == before else { throw CocoaError(.fileWriteFileExists) }
            if next != before { try next.write(to: url, options: .atomic) }
        } catch { Log.info("model defaults export unavailable: \(error.localizedDescription)") }
    }
}
