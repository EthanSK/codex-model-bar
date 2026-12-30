import AppKit

/// Ethan wants “switch to the other chat after unpinning” to live in Model Bar.
/// Listen to the input delivered to Codex. A database write alone could be sync
/// or an agent cleaning up pins while Ethan is reading. — GPT-6.3 Astra
final class UnpinController {
    static let preference = "openPreviousChatOnUnpin"
    private let defaults: UserDefaults
    private var writerLock: FileHandle?
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var pid: pid_t?
    private var window: CGWindowID?
    private var generation: UInt = 0
    private var pending: Task<Void, Never>?
    private var press: CGPoint?
    private var released = false
    private var clickAction: (() -> Void)?
    private var observers = [NSObjectProtocol]()
    private let read: () -> CodexPinnedChatRoute?
    private let open: @MainActor (UUID, pid_t) -> Bool
    private let isUnpin: (pid_t, CGPoint?) -> Bool
    private let foreground: (pid_t) -> Bool

    init(defaults: UserDefaults = .standard,
         read: @escaping () -> CodexPinnedChatRoute? = { CodexPinnedChatRoute.read() },
         open: @escaping @MainActor (UUID, pid_t) -> Bool = CodexPinnedChatRoute.open,
         isUnpin: @escaping (pid_t, CGPoint?) -> Bool = CodexPinNavigation.isUnpinControl,
         foreground: @escaping (pid_t) -> Bool = { NSWorkspace.shared.frontmostApplication?.processIdentifier == $0 && AX.isTrusted }) {
        self.isUnpin = isUnpin
        self.defaults = defaults
        self.read = read
        self.open = open
        self.foreground = foreground
    }

    deinit { stop() }

    var isEnabled: Bool { defaults.object(forKey: Self.preference) as? Bool ?? true }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.preference)
        if !enabled { detach() }
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                       app.processIdentifier != self.pid { return }
                    self.cancel()
                }
            })
        }
    }

    func stop() {
        detach()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
        writerLock = nil
    }

    func update(_ snapshot: CodexWindowTracker.Snapshot) {
        guard isEnabled, snapshot.codexIsFrontmost, let target = snapshot.codexPID,
              let focused = snapshot.focusedWindowID, AX.isTrusted else {
            if port != nil { detach() }
            return
        }
        if writerLock == nil {
            writerLock = PaneClickFocusController.writerLock(filename: "unpin-navigation.lock")
        }
        guard writerLock != nil else { return }
        attach(pid: target, window: focused)
    }

    /// A per-process tap also sees CGEvent.postToPid from Mouse and Wand,
    /// which a global shortcut monitor can miss. Never consume or replay input.
    var isListening: Bool { port.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func attach(pid target: pid_t, window focused: CGWindowID) {
        if window != focused { cancel(); window = focused }
        if pid == target, isListening { return }
        detach()
        guard isEnabled else { return }
        let events: [CGEventType] = [.keyDown, .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreateForPid(pid: target, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: { _, type, event, context in
                if let context {
                    MainActor.assumeIsolated {
                        Unmanaged<UnpinController>.fromOpaque(context).takeUnretainedValue().handle(type, event)
                    }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Log.info("unpin: Codex input listener unavailable")
            return
        }
        guard let runSource = CFMachPortCreateRunLoopSource(nil, tap, 0) else { CFMachPortInvalidate(tap); return }
        pid = target
        window = focused
        port = tap
        source = runSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Log.info("unpin: listening to Codex")
    }

    private func detach() {
        cancel()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
        pid = nil
        window = nil
    }

    private func cancel() {
        generation &+= 1
        press = nil
        clickAction = nil
        released = false
        pending?.cancel()
        pending = nil
    }

    static func isToggle(key: Int64, flags: CGEventFlags, repeating: Bool) -> Bool {
        let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn]
        return !repeating && key == 35 && flags.intersection(modifiers) == [.maskCommand, .maskAlternate]
    }

    // Only Mouse 542–551 switched chats itself. Both earlier and newer
    // versions send Codex the shortcut alone. — GPT-6.3 Astra
    static func mouseNavigatesAfterUnpin(build: Int) -> Bool {
        (542...551).contains(build)
    }

    static func legacySender(_ source: pid_t) -> Bool {
        guard source > 0, let app = NSRunningApplication(processIdentifier: source),
              app.bundleIdentifier == "com.ethan.agentic-mouse" else { return false }
        // A bundle cached at the same path may still describe the old build
        // after Mouse updates while the toolbar stays open.
        guard let url = app.bundleURL?.appendingPathComponent("Contents/Info.plist"),
              let data = try? Data(contentsOf: url),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let build = info["CFBundleVersion"] as? String, let number = Int(build) else { return true }
        return mouseNavigatesAfterUnpin(build: number)
    }

    @MainActor private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancel()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return
        }
        if type == .leftMouseUp {
            guard let down = press else { return }
            press = nil
            guard hypot(event.location.x - down.x, event.location.y - down.y) <= 6 else { cancel(); return }
            released = true
            clickAction?()
            clickAction = nil
            return
        }
        cancel()
        guard let pid else { return }
        let ticket = generation
        if type == .keyDown {
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if Self.isToggle(key: key, flags: event.flags, repeating: repeated) {
                guard foreground(pid), !Self.legacySender(pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventSourceUnixProcessID))) else { return }
                begin(pid, ticket: ticket, before: read())
                return
            }
            // A focused Unpin menu item can also be activated with Return.
            guard !repeated, key == 36, event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty else { return }
        } else if type != .leftMouseDown { return }

        let point = type == .leftMouseDown ? event.location : nil
        press = point
        // Hit-test the pressed control before it disappears on mouse-up. Read
        // neither chat content nor the whole sidebar for ordinary clicks.
        let isUnpin = self.isUnpin, read = self.read
        AX.enqueueAction { [weak self] in
            guard isUnpin(pid, point) else { return }
            let route = read()
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                if point == nil || self.released { self.begin(pid, ticket: ticket, before: route) }
                else { self.clickAction = { [weak self] in self?.begin(pid, ticket: ticket, before: route) } }
            }
        }
    }

    @MainActor private func begin(_ pid: pid_t, ticket: UInt, before: CodexPinnedChatRoute?) {
        let allowed: @MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.generation == ticket && self.pid == pid && self.isEnabled && self.foreground(pid)
        }
        guard allowed() else { return }
        let read = self.read, open = self.open
        if let before {
            guard before.unpinDestination != nil else { return }
            pending = Task {
                await before.advance(allowed: allowed, read: read, open: { open($0, pid) })
            }
        } else {
            // An unreadable settings database is not an empty Pinned list.
            AX.enqueueAction { [weak self] in
                guard let sidebar = CodexPinNavigation.capture(pid: pid) else { return }
                DispatchQueue.main.async {
                    guard let self, allowed() else { return }
                    self.pending = Task { await sidebar.advance(pid: pid, allowed: allowed) }
                }
            }
        }
    }
}
