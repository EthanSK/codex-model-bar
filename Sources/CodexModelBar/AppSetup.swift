// First-launch setup supplies missing native shortcuts. Claude setup uses the
// bundled bridge before Claude Code is installed; the native CLI owns sign-in.
import AppKit

final class AppSetup {
    /// Installation is separate from account/model access; do not launch a turn to test either.
    static func isAntigravityInstalled(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                       path: String = ProcessInfo.processInfo.environment["PATH"] ?? "",
                                       isExecutable: (String) -> Bool = {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: $0, isDirectory: &directory)
            && !directory.boolValue && FileManager.default.isExecutableFile(atPath: $0)
    }) -> Bool {
        let configURL = home.appendingPathComponent(".codex-claude-bridge/config.json")
        let config = (try? Data(contentsOf: configURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let command = config?["antigravityPath"] as? String ?? "agy"
        if command.contains("/") { return isExecutable(command) }
        let directories = [home.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
            + path.split(separator: ":").map(String.init)
        return directories.contains { isExecutable(URL(fileURLWithPath: $0).appendingPathComponent(command).path) }
    }

    @MainActor
    static func geminiSetupAlert(installed: Bool, listed: Bool) -> NSAlert {
        let alert = NSAlert()
        if !installed {
            alert.messageText = "Install Antigravity CLI"
            alert.informativeText = "Gemini 4 Neon runs through Antigravity CLI. Install it, then sign in with Google AI Pro or Ultra. Codex will use it automatically."
            alert.addButton(withTitle: "Open Install Guide")
            alert.addButton(withTitle: "Later")
        } else if !listed {
            alert.messageText = "Gemini 4 Neon isn't in Codex yet"
            alert.informativeText = "Reopen Codex. If Neon is still missing, add it in the bridge settings."
            alert.addButton(withTitle: "Open Setup Guide")
            alert.addButton(withTitle: "Later")
        } else {
            alert.messageText = "Antigravity CLI is installed"
            alert.informativeText = "Sign in with Google AI Pro or Ultra if you haven't. Codex will use that login automatically."
            alert.addButton(withTitle: "Done")
        }
        return alert
    }

    @MainActor
    static func showGeminiSetup(listed: Bool) {
        let installed = isAntigravityInstalled()
        let alert = geminiSetupAlert(installed: installed, listed: listed)
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let destination = !installed ? "https://antigravity.google/docs/getting-started/"
            : !listed ? "https://github.com/EthanSK/claude-in-codex#optional-gemini-4-neon" : nil
        if let destination, let url = URL(string: destination) { NSWorkspace.shared.open(url) }
    }

    enum ClaudeSetupResult: Int32 {
        case installed = 0
        case existingBridge = 10
        case needsClaudeCode = 11
        case needsSignIn = 12
        case missingPayload = 13
        case ready = 14
        case busy = 15
        case updatedModels = 16
        case failed = 1
    }

    static var claudeBridgeConfigured: Bool {
        FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.codex-claude-bridge.plist").path)
    }

    // Verified working M5 bindings (Ethan: “same shortcuts I have on my M5”).
    // Keep defaults here, separate from the shared reader used for every action.
    static let requiredBindings = [
        ("composer.increaseReasoningEffort", "Command+Control+Up"),
        ("composer.decreaseReasoningEffort", "Ctrl+Command+Down"),
        ("composer.toggleFastMode", "Ctrl+Shift+S"),
    ]

    @discardableResult
    static func configureShortcuts(at url: URL) throws -> Int {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let before = exists ? try Data(contentsOf: url) : Data("[]".utf8)
        // Do not replace malformed files or discard fields newer Codex versions use.
        guard var bindings = try JSONSerialization.jsonObject(with: before) as? [[String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var added = 0
        for (command, key) in requiredBindings {
            // An explicit null is a deliberate disabled shortcut, not missing setup.
            guard !bindings.contains(where: { $0["command"] as? String == command }) else { continue }
            let candidate = CodexShortcuts.parse(key)
            let conflict = bindings.contains { binding in
                guard let existing = binding["key"] as? String,
                      let parsed = CodexShortcuts.parse(existing) else { return false }
                return parsed == candidate
            }
            guard !conflict else { continue } // Never steal another command's chord.
            bindings.append(["command": command, "key": key])
            added += 1
        }
        guard added > 0 else { return 0 }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if exists {
            guard try Data(contentsOf: url) == before else { throw CocoaError(.fileWriteFileExists) }
            // Retain a single setup backup; repeated launches do not rewrite it.
            let backup = url.appendingPathExtension("before-model-bar-setup")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try before.write(to: backup, options: .withoutOverwriting)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            }
        } else if FileManager.default.fileExists(atPath: url.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        let data = try JSONSerialization.data(withJSONObject: bindings, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return added
    }

    static func start() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        do {
            let count = try configureShortcuts(at: home.appendingPathComponent(".codex/keybindings.json"))
            Log.info("setup shortcuts-added=\(count)")
        } catch { Log.info("setup shortcuts unchanged: \(error.localizedDescription)") }
    }

    static func setupClaude(install: Bool, automatic: Bool = false,
                            completion: @escaping @MainActor (ClaudeSetupResult) -> Void) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        // The native sign-in status check and installer run off the UI thread.
        DispatchQueue.global(qos: .utility).async {
            var result = ClaudeSetupResult.missingPayload
            defer {
                let outcome = result
                DispatchQueue.main.async { completion(outcome) }
            }
            guard let script = Bundle.main.url(forResource: "setup-claude", withExtension: "sh") else { return }
            do {
                let log = home.appendingPathComponent("Library/Logs/Codex Model Bar/setup.log")
                let output: FileHandle
                if install {
                    try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
                    FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
                    output = try FileHandle(forWritingTo: log)
                } else {
                    output = FileHandle.nullDevice
                }
                defer { if install { try? output.close() } }
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [script.path, automatic ? "--automatic" : install ? "--install" : "--inspect"]
                process.standardOutput = output
                process.standardError = output
                try process.run()
                process.waitUntilExit()
                result = ClaudeSetupResult(rawValue: process.terminationStatus) ?? .failed
                Log.info("setup claude install=\(install) exit=\(process.terminationStatus)")
            } catch {
                result = .failed
                Log.info("setup claude unavailable: \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    static func showClaudeSetupResult(_ result: ClaudeSetupResult, install: () -> Void) {
        let alert = NSAlert()
        switch result {
        case .needsClaudeCode:
            alert.messageText = "Install Claude Code"
            alert.informativeText = "Install Claude Code using Anthropic’s guide, then sign in. Codex will use it automatically."
            alert.addButton(withTitle: "Open Install Guide")
            alert.addButton(withTitle: "Later")
        case .needsSignIn:
            alert.messageText = "Sign in to Claude Code"
            alert.informativeText = "Run claude auth login in Terminal and sign in with your Claude subscription. Codex will use that login automatically."
            alert.addButton(withTitle: "Copy Sign-in Command")
            alert.addButton(withTitle: "Later")
        case .ready:
            alert.messageText = "Add Claude and Gemini to Codex?"
            alert.informativeText = "Claude and Gemini requests will go through a local service on your Mac. GPT will still use your ChatGPT account. Reopen Codex after setup to see them in the picker."
            alert.addButton(withTitle: "Add")
            alert.addButton(withTitle: "Cancel")
        case .installed, .updatedModels:
            alert.messageText = "Claude and Gemini setup completed"
            alert.informativeText = "Quit and reopen Codex to see Claude and Gemini."
            alert.addButton(withTitle: "Done")
        case .existingBridge:
            alert.messageText = "A Claude bridge is already set up"
            alert.addButton(withTitle: "Done")
        case .busy:
            alert.messageText = "Claude setup is already running"
            alert.addButton(withTitle: "Done")
        case .missingPayload, .failed:
            alert.messageText = "Couldn’t set up Claude"
            alert.informativeText = result == .missingPayload
                ? "Download the latest Model Bar and try again."
                : "Setup details are in the Model Bar setup log."
            alert.addButton(withTitle: result == .missingPayload ? "Done" : "Open Setup Log")
            if result == .failed { alert.addButton(withTitle: "Done") }
        }
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        switch result {
        case .needsClaudeCode:
            if let url = URL(string: "https://code.claude.com/docs/en/overview#get-started") {
                NSWorkspace.shared.open(url)
            }
        case .needsSignIn:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("claude auth login", forType: .string)
        case .ready:
            install()
        case .failed:
            let log = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/Codex Model Bar/setup.log")
            NSWorkspace.shared.open(log)
        default: break
        }
    }
}
