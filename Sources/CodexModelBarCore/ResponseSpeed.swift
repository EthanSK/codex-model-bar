// Speed values and passive observations shared by the toolbar.
import Foundation

/// Codex's response speed choices.
public enum ResponseSpeed: String, CaseIterable, Codable, Sendable {
    case standard = "Standard"
    case fast = "Fast"
    case ultrafast = "Ultrafast"

    /// Reads one of a model's `additionalSpeedTiers` entries (`"fast"`, `"ultrafast"`); unknown tiers are ignored.
    public init?(speedTier: String) {
        guard let speed = Self.allCases.first(where: { $0 != .standard && $0.rawValue.lowercased() == speedTier }) else { return nil }
        self = speed
    }

    /// Reads the top-level `service_tier` from Codex's `~/.codex/config.toml`; nil when it is absent or unrecognised.
    ///
    /// Codex desktop (26.1027) saves every chat speed change there as the new-chat default, including a `/fast` or
    /// `/ultrafast` typed in Codex itself: `default` (Standard), `priority` (Fast) or `ultrafast`.
    public init?(codexConfig: String) {
        for line in codexConfig.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { return nil } // Top-level keys end at the first table; a `profiles.<name>.service_tier` is not read because no profile is active here.
            let parts = trimmed.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "service_tier" else { continue }
            switch parts[1].prefix(while: { $0 != "#" }).trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'")) {
            case "default": self = .standard
            case "priority", "fast": self = .fast // Codex writes `priority` for Fast; `fast` is its catalogue name for the same tier.
            case "ultrafast": self = .ultrafast
            default: return nil
            }
            return
        }
        return nil
    }

    /// The slash command Codex runs for this tier. Codex has no `/standard`.
    public var command: String? {
        switch self {
        case .standard: return nil
        case .fast, .ultrafast: return "/\(rawValue.lowercased())"
        }
    }
}

/// Passive display evidence only. Codex 26.1218 hides the Fast bolt from
/// Accessibility but still lays out a 14 pt icon and 4 pt gap before the name.
public enum SpeedButtonLayout: String, Sendable {
    case plain, inlineIcon

    public init?(button: CGRect, firstLabel: CGRect, lastLabel: CGRect) {
        guard !button.isEmpty, !firstLabel.isEmpty, !lastLabel.isEmpty,
              button.contains(firstLabel), button.contains(lastLabel),
              firstLabel.minX <= lastLabel.minX else { return nil }
        // The measured 28 pt composer button has 9 pt padding at either end.
        // Scale with the control, never with the length of the model name.
        let scale = button.height / 28
        let padding: CGFloat = 9
        let iconAndGap: CGFloat = 14 + 4
        let leading = (firstLabel.minX - button.minX) / scale
        let trailing = (button.maxX - lastLabel.maxX) / scale
        guard abs(trailing - padding) <= 2, abs(firstLabel.midY - lastLabel.midY) <= 2 * scale else { return nil }
        if abs(leading - padding) <= 2 { self = .plain }
        else if abs(leading - padding - iconAndGap) <= 2 { self = .inlineIcon }
        else { return nil } // Unknown layout or a partial transition.
    }
}

/// Best-effort speed inferred from commands the bar posted, each starting from the speed the toolbar last showed; shared by its buttons and wheel.
public struct ResponseSpeedMemory {
    public var speed: ResponseSpeed? // Nil only when no valid saved estimate exists; the existing unknown-speed Ultrafast assumption still applies.

    public init() {}

    /// Restores the last recorded speed from one bounded, plain-text value.
    public init(contentsOf url: URL) throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: 11) ?? Data() // The longest stored value is "Ultrafast\n" (10 bytes); reject larger or corrupt files without reading them all.
        guard data.count <= 10, let text = String(data: data, encoding: .utf8),
              let restored = ResponseSpeed(rawValue: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        speed = restored
    }

    /// Replaces the same tiny file after a command; never appends a growing history.
    public func write(to url: URL) throws {
        guard let speed else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((speed.rawValue + "\n").utf8).write(to: url, options: .atomic) // An interrupted write must not leave half a speed name for the next launch.
    }

    /// Standard repeats the remembered tier, assuming Ultrafast when no command has been tracked.
    public func toggle(for requested: ResponseSpeed) -> ResponseSpeed {
        requested == .standard ? (speed ?? .ultrafast) : requested // Ethan accepts an Ultrafast guess before the bar has tracked speed; do not restore UI discovery (task 01a0d315-7d5e-7be0-bc08-80626ca0729b).
    }

    /// Repeating a tier turns it off; switching tiers replaces the previous tier.
    public mutating func recordPostedToggle(_ toggled: ResponseSpeed) {
        guard toggled != .standard else { return }
        speed = speed == toggled ? .standard : toggled // From unknown, retain the posted tier so a second Standard click can undo it if the assumption was wrong.
    }

    /// Ethan's speed indicator follows the focused composer. The saved speed
    /// belongs to new chats. Never use this estimate to verify a command.
    public func displayedSpeed(iconVisible: Bool, offered: [ResponseSpeed], saved: ResponseSpeed?,
                               layout: SpeedButtonLayout? = nil) -> ResponseSpeed {
        if !iconVisible {
            if layout == .plain { return .standard }
            if layout == .inlineIcon, offered.contains(.fast) {
                // Fast is aria-hidden. Both tiers occupy the same space. On
                // dual-tier models retain a saved Ultrafast hint, but don't
                // upgrade a hidden bolt from stale toolbar memory alone.
                return saved == .ultrafast && offered.contains(.ultrafast) ? .ultrafast : .fast
            }
            return saved == .fast && (offered.isEmpty || offered.contains(.fast)) ? .fast : .standard
        }
        if offered.count == 1, let only = offered.first { return only } // Most models offer only Fast, so the icon alone identifies it.
        for estimate in [saved, speed] { // Codex's saved choice comes first: it also records a `/ultrafast` Ethan types in Codex, which the bar's own memory missed and showed as Fast (2026-11-03, Claude session 719981e1).
            if let estimate, estimate != .standard, offered.isEmpty || offered.contains(estimate) { return estimate }
        }
        return .ultrafast // The existing unknown-speed assumption; it also matches Ethan's `service_tier = "ultrafast"` default for new chats.
    }
}

/// Slash commands toggle an already selected tier OFF. The combined Astra shortcut
/// reads their descriptions; the ordinary speed control sends a native cycle.
public enum SpeedCommandState: Equatable {
    case enabled, disabled

    public static func read(title: String, speed: ResponseSpeed) -> Self? {
        guard speed != .standard else { return nil }
        let text = title.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        let name = speed.rawValue.lowercased()
        let description: String
        if text.hasPrefix("/\(name) ") { description = String(text.dropFirst(name.count + 2)) }
        else if text.hasPrefix("\(name) ") { description = String(text.dropFirst(name.count + 1)) }
        else { return nil }
        if description == "turn off \(name) and return to standard speed" { return .enabled }
        switch speed {
        case .standard: return nil
        case .fast:
            guard let suffix = ["x speed, increased usage", "x speed, more usage"].first(where: description.hasSuffix),
                  let multiplier = Double(description.dropLast(suffix.count)),
                  multiplier.isFinite, multiplier > 0 else { return nil }
            return .disabled
        case .ultrafast:
            let expected = "the fastest available responses for latency-sensitive work"
            return description == expected || description == expected + "." ? .disabled : nil // Live model metadata adds a period; the renderer's default description omits it.
        }
    }
}
