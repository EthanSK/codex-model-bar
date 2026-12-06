import AppKit
import ApplicationServices
import CodexModelBarCore

if Array(CommandLine.arguments.dropFirst()) == [VoiceSpeedCommand.argument] {
    exit(VoiceSpeedCommand.runClient())
}
if Array(CommandLine.arguments.dropFirst()) == [VoiceSetupCommand.argument] {
    exit(VoiceSetupCommand.runClient())
}

// Read-only maintainer snapshot; never starts another toolbar or touches Codex.
if Array(CommandLine.arguments.dropFirst()) == ["--export-model-defaults-v1"] {
    do {
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Codex Model Bar/models.json")
        let models = try JSONDecoder().decode([CodexModel].self, from: Data(contentsOf: file))
        guard !models.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(Preferences.snapshotModelDefaults(models: models)), as: UTF8.self))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Model defaults unavailable: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

// Exercise the final bundle's actual loader without starting AX, login items,
// keyboard routing, a toolbar or an update check on a build/test worker.
if CommandLine.arguments.contains("--check-packaged-launch") {
    guard let profile = Bundle.main.url(forResource: "model-defaults", withExtension: "json"),
          let bytes = try? Data(contentsOf: profile), (try? ModelDefaults.read(bytes)) != nil else {
        FileHandle.standardError.write(Data("Packaged model defaults are missing or invalid.\n".utf8))
        exit(70)
    }
    let info = Bundle.main.infoDictionary ?? [:]
    let value: [String: Any] = ["packagedLaunch": "ok", "version": info["CFBundleShortVersionString"] as? String ?? "dev",
                 "build": info["CFBundleVersion"] as? String ?? "dev",
                 "accessibilityTrusted": AXIsProcessTrusted(), "modelDefaultsExport": 1]
    let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    exit(0)
}

// Entry point. The app is an accessory (LSUIElement): no Dock icon, no menu bar.
// AppController owns everything: window tracking, the bar panel, model loading and
// the switcher.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = AppController()
app.delegate = controller
app.run()
