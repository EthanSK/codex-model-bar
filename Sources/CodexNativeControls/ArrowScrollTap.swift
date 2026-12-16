import CoreGraphics
import Foundation

public final class ArrowScrollTap {
    let handle: (CGEventType, CGEvent) -> Bool
    public private(set) var port: CFMachPort!
    public private(set) var source: CFRunLoopSource!
    public var valid: Bool { CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) }

    public init?(handle: @escaping (CGEventType, CGEvent) -> Bool) {
        self.handle = handle
        let ref = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
            eventsOfInterest: ArrowScrollKeys.mask, callback: { _, type, event, info in
                if let info, Unmanaged<ArrowScrollTap>.fromOpaque(info).takeUnretainedValue().handle(type, event) { return nil }
                return Unmanaged.passUnretained(event)
            }, userInfo: ref) else { return nil }
        port = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        if source == nil { CFMachPortInvalidate(tap); return nil }
    }
}
