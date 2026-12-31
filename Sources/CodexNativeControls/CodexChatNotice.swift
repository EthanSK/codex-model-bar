import Foundation
import SQLite3
import UserNotifications
import os

/// Ethan wants a single silent, clickable Codex banner for each confirmed
/// change. Model Bar and Mouse use the same delivery and visible name rules.
/// Moved from Agentic Mouse build 562. — GPT-6.3 Astra
public struct CodexChatNotice: Equatable, Sendable {
    public let threadID: String
    public enum Action: String, Sendable { case pinned = "Pinned", unpinned = "Unpinned", archived = "Archived" }
    public let action: Action
    public let chatName: String

    public init(threadID: String, isPinned: Bool, chatName: String) {
        self.init(threadID: threadID, action: isPinned ? .pinned : .unpinned, chatName: chatName)
    }

    public init(threadID: String, action: Action, chatName: String) {
        self.threadID = threadID
        self.action = action
        self.chatName = chatName
    }

    public var taskURL: URL? {
        guard let id = UUID(uuidString: threadID) else { return nil }
        return Self.link(to: id)
    }

    public static func link(to id: UUID) -> URL? {
        URL(string: "codex://threads/\(id.uuidString.lowercased())")
    }

    public var content: UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = action.rawValue
        content.body = chatName
        if let taskURL { content.userInfo = ["codexTaskURL": taskURL.absoluteString] }
        // No sound: chat feedback must not interrupt current media or recording.
        return content
    }
}

/// Use the existing Codex-branded notification app when this Mac has it.
/// Notification Centre takes the small app icon from the sender's bundle,
/// so attaching an image to an Agentic Mouse notification cannot fix it.
public enum CodexChatSender {
    public static func executable(codexDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) -> URL? {
        let bundle = codexDirectory.appendingPathComponent("apps/Codex Completion.app")
        let metadataURL = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: metadataURL),
              let metadata = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              metadata["CFBundleIdentifier"] as? String == "com.ethansk.codex-completion-v2",
              metadata["CFBundleExecutable"] as? String == "terminal-notifier" else { return nil }
        let executable = bundle.appendingPathComponent("Contents/MacOS/terminal-notifier")
        return FileManager.default.isExecutableFile(atPath: executable.path) ? executable : nil
    }

    public static func arguments(for notice: CodexChatNotice, notificationID: UUID = UUID()) -> [String] {
        var arguments = [
            "-title", notice.content.title, "-message", notice.chatName,
            "-group", "codex-\(notice.action == .archived ? "archive" : "pin")-\(notificationID.uuidString)"
        ]
        if let taskURL = notice.taskURL {
            arguments += ["-open", taskURL.absoluteString]
        }
        return arguments
    }

    public static func send(_ notice: CodexChatNotice, using executable: URL, environment: [String: String]) throws {
        let process = Process()
        process.environment = environment
        process.executableURL = executable
        // Pass chat names as data, never through a shell. The shared sender is
        // silent and keeps its Codex icon, click target and retained history.
        process.arguments = arguments(for: notice)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { child in
            if child.terminationStatus != 0 {
                Logger(subsystem: "com.ethansk.codex-native-controls", category: "codex-chat-notifications")
                    .error("Shared chat notification sender failed: \(child.terminationStatus)")
            }
        }
        try process.run()
        // Never wait on the main input thread while the banner is displayed.
    }
}

/// Only visible names are read. `threads.title` contains the initial prompt in
/// current Codex versions and must never become notification text.
public struct CodexThreadNameReader: Sendable {
    private let codexDirectory: URL

    public init(codexDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) {
        self.codexDirectory = codexDirectory
    }

    public func name(for threadID: String) -> String? {
        var database: OpaquePointer?
        let databaseURL = codexDirectory.appendingPathComponent("state_5.sqlite")
        let opened = sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY, nil)
        defer { if let database { sqlite3_close(database) } }
        if opened == SQLITE_OK, let database {
            sqlite3_busy_timeout(database, 100)
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            if sqlite3_prepare_v2(database, "SELECT name FROM threads WHERE id = ?", -1, &statement, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(statement, 1, threadID, -1, transient)
                if sqlite3_step(statement) == SQLITE_ROW,
                   let value = sqlite3_column_text(statement, 0),
                   let name = Self.cleaned(String(cString: value)) {
                    return name
                }
            }
        }
        // Older chats can retain their visible rename only in the session
        // index. The last matching rename wins; malformed partial lines skip.
        let indexURL = codexDirectory.appendingPathComponent("session_index.jsonl")
        guard let data = try? Data(contentsOf: indexURL, options: .mappedIfSafe) else { return nil }
        var name: String?
        for line in data.split(separator: 0x0A) {
            guard let row = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  row["id"] as? String == threadID,
                  let value = row["thread_name"] as? String,
                  let cleaned = Self.cleaned(value) else { continue }
            name = cleaned
        }
        return name
    }

    private static func cleaned(_ value: String) -> String? {
        let name = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.isEmpty ? nil : name
    }
}
