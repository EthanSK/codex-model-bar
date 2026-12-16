import Foundation

/// One physical hold stays bound to its first destination. The freshness limit
/// applies to a read, not to the key. Never post a wheel while re-confirming a
/// missing destination or use a stale reply to resume. — GPT-6.3 Astra
public struct ArrowScrollHold {
    public enum Proof { case same, unavailable, changed }
    public enum Decision { case resume, pause, stop }

    public private(set) var pausedAt: TimeInterval?
    public init() {}

    public mutating func check(_ proof: Proof, at now: TimeInterval, released: Bool) -> Decision {
        if released && pausedAt != nil { return .stop }
        switch proof {
        case .changed: return .stop
        case .unavailable:
            guard !released else { return .stop }
            if pausedAt == nil { pausedAt = now }
            return .pause
        case .same:
            pausedAt = nil
            return .resume
        }
    }
}
