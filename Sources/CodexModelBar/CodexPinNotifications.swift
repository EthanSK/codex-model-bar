import AppKit
import CodexNativeControls
import UserNotifications

/// Ethan wants a banner for a confirmed pin or unpin, including another
/// chat changed by an agent. Only UnpinController can navigate on input.
/// There is no click, focus or toolbar visibility requirement here. — GPT-6.3 Astra
final class CodexPinNotifications: NSObject, UNUserNotificationCenterDelegate {
    private var lock: FileHandle?
    private var watcher: CodexPinWatcher?
    private var observations = [(NotificationCenter, NSObjectProtocol)]()
    private var generation = 0

    func start() {
        guard lock == nil, let handle = PaneClickFocusController.writerLock(filename: "pin-notifications.lock") else { return }
        lock = handle
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        for (center, names, active) in [
            (workspace, [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                         NSWorkspace.sessionDidResignActiveNotification], false),
            (workspace, [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                         NSWorkspace.sessionDidBecomeActiveNotification], true),
            (distributed, [Notification.Name("com.apple.screenIsLocked")], false),
            (distributed, [Notification.Name("com.apple.screenIsUnlocked")], true)
        ] {
            for name in names {
                let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.setActive(active)
                }
                observations.append((center, token))
            }
        }
        setActive(true)
    }

    func stop() {
        for (center, token) in observations { center.removeObserver(token) }
        observations.removeAll()
        setActive(false)
        lock = nil
    }

    private func setActive(_ active: Bool) {
        guard !active || watcher == nil else { return }
        generation += 1
        watcher?.stop()
        watcher = nil
        guard active, lock != nil, Self.unlocked else { return }
        let expected = generation
        let watcher = CodexPinWatcher { [weak self] notice in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == expected, Self.unlocked else { return }
                self.deliver(notice, generation: expected)
            }
        }
        self.watcher = watcher
        watcher.start()
    }

    private static var unlocked: Bool {
        guard let state = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return state[kCGSessionOnConsoleKey] as? Bool == true && state["CGSSessionScreenIsLocked"] as? Bool != true
    }

    private func deliver(_ notice: CodexChatNotice, generation expected: Int) {
        // Keep the existing Codex identity, silent presentation and exact
        // click target. Never try a second identity after starting delivery.
        if let executable = CodexChatSender.executable() {
            do {
                try CodexChatSender.send(notice, using: executable, environment: [
                    "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                    "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": FileManager.default.temporaryDirectory.path
                ])
                Log.info("pin-notifications action=\(notice.action.rawValue) sender=started")
            } catch { Log.info("pin-notifications sender=launch-failed") }
            return
        }
        // Public installations may have no separate Codex notification app.
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task { @MainActor [weak self] in
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            } else if ![.authorized, .provisional].contains(settings.authorizationStatus) { return }
            guard self?.generation == expected, Self.unlocked else { return }
            let request = UNNotificationRequest(identifier: "codex-pin-\(UUID())", content: notice.content, trigger: nil)
            do { try await center.add(request) } catch { Log.info("pin-notifications submission=failed") }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let value = response.notification.request.content.userInfo["codexTaskURL"] as? String,
           let url = URL(string: value), let id = UUID(uuidString: url.lastPathComponent),
           url == CodexChatNotice.link(to: id) {
            DispatchQueue.main.async { if Self.unlocked { NSWorkspace.shared.open(url) } }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

/// Watch Codex's own commits with macOS file notifications, not a repeated
/// query or an app-server connection that may never see desktop changes.
/// All file handles, reads and the previous snapshot live on one serial queue.
final class CodexPinWatcher {
    private let queue = DispatchQueue(label: "codex-pin-changes", qos: .utility)
    private let file: URL
    private let names: CodexThreadNameReader
    private let send: (CodexChatNotice) -> Void
    private let read: (URL) -> CodexPinSnapshot?
    private var sources = [String: DispatchSourceFileSystemObject]()
    private var pending: DispatchWorkItem?
    private var previous: CodexPinSnapshot?

    init(file: URL = CodexPinSnapshot.stateFile,
         read: @escaping (URL) -> CodexPinSnapshot? = { CodexPinSnapshot.read(from: $0, busyMilliseconds: 100) },
         send: @escaping (CodexChatNotice) -> Void) {
        self.file = file
        self.names = CodexThreadNameReader(codexDirectory: file.deletingLastPathComponent())
        self.read = read
        self.send = send
    }

    func start() {
        queue.async {
            guard self.sources.isEmpty else { return }
            self.attach(self.file.deletingLastPathComponent().path)
            self.refresh()
            self.capture(retry: true)
        }
    }

    func stop() {
        queue.async {
            self.pending?.cancel()
            self.pending = nil
            self.sources.values.forEach { $0.cancel() }
            self.sources.removeAll()
            self.previous = nil
        }
    }

    private func attach(_ path: String) {
        let fd = open(path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self, self.sources[path]?.handle == fd else { return }
            let changed = self.refresh()
            if changed || path != self.file.deletingLastPathComponent().path { self.schedule() }
        }
        sources[path] = source
        source.resume()
    }

    // The directory catches file creation and atomic swaps. Ignore unrelated
    // entries. A WAL rotation is normal, a new settings database is a baseline.
    @discardableResult
    private func refresh() -> Bool {
        var changed = false
        for path in [file.path, file.path + "-wal"] {
            var disk = stat(), watched = stat()
            let exists = stat(path, &disk) == 0
            if let source = sources[path] {
                if exists, fstat(source.handle, &watched) == 0,
                   disk.st_dev == watched.st_dev, disk.st_ino == watched.st_ino { continue }
                sources.removeValue(forKey: path)?.cancel()
            } else if !exists { continue }
            if path == file.path { previous = nil }
            if exists { attach(path) }
            changed = true
        }
        return changed
    }

    // Coalesce a transaction's writes without starving a busy sidebar.
    private func schedule(retry: Bool = false) {
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.capture(retry: !retry)
        }
        pending = work
        queue.asyncAfter(deadline: .now() + .milliseconds(retry ? 160 : 20), execute: work)
    }

    private func capture(retry: Bool) {
        guard sources[file.path] != nil else { return }
        guard let snapshot = read(file) else {
            // A lock or partial migration never means "everything unpinned".
            if retry { schedule(retry: true) }
            else { Log.info("pin-notifications active-pins=unavailable") }
            return
        }
        guard !refresh() else { schedule(); return }
        defer { previous = snapshot }
        guard let previous, previous.owner == snapshot.owner else {
            Log.info("pin-notifications active-pins=watching")
            return
        }
        let before = Set(previous.pins), after = Set(snapshot.pins)
        for (ids, pinned) in [(after.subtracting(before), true), (before.subtracting(after), false)] {
            for id in ids {
                let thread = id.uuidString.lowercased()
                guard let name = names.name(for: thread) else { continue }
                send(CodexChatNotice(threadID: thread, isPinned: pinned, chatName: name))
            }
        }
    }
}
