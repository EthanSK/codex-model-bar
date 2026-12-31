// MOVED FROM Agentic Mouse, Sources/AgenticMouseApp/CodexPinnedChatRoute.swift (build 551).
// Model Bar owns the follow-up for all manual unpins. Mouse and Wand only send
// the regular Codex shortcut. Their panel can close immediately. — GPT-6.3 Astra
import AppKit
import CodexNativeControls
import OSLog
import SQLite3

/// Ethan works up through Pinned. Capture IDs before the native toggle so a
/// busy Electron accessibility tree or a dismissed Wand panel cannot lose
/// the destination. Never write Codex's settings. — GPT-6.3 Astra
struct CodexPinnedChatRoute: Equatable, Sendable {
    let owner: String
    let pins: [UUID]
    let selected: UUID

    static func link(to id: UUID) -> URL? {
        CodexChatNotice.link(to: id)
    }

    static func read(from file: URL = CodexPinSnapshot.stateFile) -> Self? {
        guard let snapshot = CodexPinSnapshot.read(from: file),
              let route = snapshot.route, route.hasPrefix("/local/"),
              let selected = UUID(uuidString: String(route.dropFirst("/local/".count))) else { return nil }
        return Self(owner: snapshot.owner, pins: snapshot.pins, selected: selected)
    }

    enum Decision: Equatable {
        case waiting, cancel, open(UUID)
    }

    // Ethan wants the chat to stay open when pinning. Only a chat that
    // was already pinned can have a destination. — GPT-6.3 Astra
    var unpinDestination: UUID? {
        guard let index = pins.firstIndex(of: selected),
              let previous = Self.previousPin(index: index, count: pins.count) else { return nil }
        return pins[previous]
    }

    func decision(after current: Self) -> Decision {
        guard let destination = unpinDestination,
              owner == current.owner, selected == current.selected else { return .cancel }
        if pins == current.pins { return .waiting }
        // Require exactly the selected chat to have left Pinned, with no reorder.
        guard pins.filter({ $0 != selected }) == current.pins else { return .cancel }
        return .open(destination)
    }

    static func previousPin(index: Int, count: Int) -> Int? {
        guard count > 1, (0..<count).contains(index) else { return nil }
        return index == 0 ? count - 1 : index - 1
    }

    private static let log = Logger(subsystem: "com.ethansk.codex-model-bar", category: "codex-pin-navigation")

    @MainActor
    static func open(_ id: UUID, pid: pid_t) -> Bool {
        guard let url = link(to: id),
              let app = NSRunningApplication(processIdentifier: pid), app.isActive,
              app.bundleURL == NSWorkspace.shared.urlForApplication(toOpen: url) else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// A press has already been accepted. Keep session, focus, PID and
    /// cancellation guards through dispatch. Closing the Wand HUD is normal.
    @MainActor
    func advance(
        allowed: () -> Bool,
        read: () -> Self? = { Self.read() },
        open: (UUID) -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while clock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
            guard !Task.isCancelled, allowed() else { return }
            guard let current = read() else { continue }
            switch decision(after: current) {
            case .waiting: continue
            case .cancel:
                Self.log.notice("Pin navigation cancelled after another sidebar change or no remaining pin")
                return
            case .open(let target):
                guard !Task.isCancelled, allowed(), clock.now < deadline, open(target) else {
                    Self.log.notice("Pinned chat link unavailable")
                    return
                }
                // A successful URL dispatch proves only that macOS accepted
                // the request. Confirm the exact selected ID, never click twice.
                for _ in 0..<40 {
                    do { try await Task.sleep(for: .milliseconds(75)) } catch { return }
                    guard allowed(), !Task.isCancelled else { return }
                    guard let observed = read() else { continue }
                    guard observed.owner == owner, observed.pins.contains(target) else { break }
                    if observed.selected == target {
                        Self.log.notice("Confirmed selected pinned chat by ID, unpin: \(self.pins.contains(self.selected))")
                        return
                    }
                    if observed.selected != selected { break }
                }
                Self.log.notice("Pinned chat link sent, selection unconfirmed")
                return
            }
        }
        Self.log.notice("Timed out waiting for Codex to change the pin")
    }
}

/// A pin can change while another chat or even the welcome page is open.
/// Navigation alone needs a selected local chat. — GPT-6.3 Astra
struct CodexPinSnapshot: Equatable, Sendable {
    static let stateFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/.codex-global-state.sqlite")
    let owner: String
    let pins: [UUID]
    let route: String?

    /// Read one consistent snapshot for the active account. The legacy
    /// global JSON and inactive owners can retain older pin orders.
    static func read(from file: URL = stateFile, busyMilliseconds: Int32 = 0) -> Self? {
        var database: OpaquePointer?
        let result = sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READONLY, nil)
        defer { if let database { sqlite3_close(database) } }
        guard result == SQLITE_OK, let database else { return nil }
        sqlite3_busy_timeout(database, busyMilliseconds)
        let sql = """
            SELECT pins.scope, pins.value, CASE WHEN json_valid(route.value) THEN CASE json_type(route.value)
                WHEN 'object' THEN json_extract(route.value, '$.route')
                WHEN 'text' THEN json_extract(route.value, '$') END END
            FROM settings AS active
            JOIN settings AS pins ON pins.scope = 'electron-owner-atoms:' || json_extract(active.value, '$')
                AND pins.key = 'app-server-pinned-thread-order-v1'
            LEFT JOIN settings AS route ON route.scope = pins.scope AND route.key = 'desktop-last-route-v1'
            WHERE active.scope = 'global' AND active.key = 'electron-renderer-content-owner'
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW,
              let scope = sqlite3_column_text(statement, 0),
              let order = sqlite3_column_text(statement, 1),
              let pins = try? JSONDecoder().decode([UUID].self, from: Data(String(cString: order).utf8)),
              Set(pins).count == pins.count else { return nil }
        let route = sqlite3_column_text(statement, 2).map { String(cString: $0) }
        return Self(owner: String(cString: scope), pins: pins, route: route)
    }
}
