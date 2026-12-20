import Foundation
import CodexModelBarCore

/// Extra selection timing only for a local development install. The installer owns the
/// fixed deadline. Removing its marker stops and clears this trace. Main queue only. — GPT-6.3 Astra
final class SelectionTrace {
    private struct Window: Decodable {
        let build: String
        let expires: TimeInterval
    }

    private let marker: URL
    private let path: URL
    private let log: DiagnosticLog
    private(set) var deadline: Date?

    init(directory: URL, build: String, now: Date = Date()) {
        marker = directory.appendingPathComponent("selection-trace.json")
        path = directory.appendingPathComponent("selection-trace.log")
        log = DiagnosticLog(url: path, maximumBytes: 64 * 1024)
        guard let data = try? Data(contentsOf: marker),
              let window = try? JSONDecoder().decode(Window.self, from: data),
              window.build == build, window.expires > now.timeIntervalSince1970,
              window.expires - now.timeIntervalSince1970 <= 3 * 3600 else {
            clear()
            return
        }
        deadline = Date(timeIntervalSince1970: window.expires)
        log.append("build=\(build) until=\(window.expires)")
    }

    func check(now: Date = Date()) {
        guard let deadline else { return }
        if now >= deadline || !FileManager.default.fileExists(atPath: marker.path) { clear() }
    }

    func record(_ event: @autoclosure () -> String, now: Date = Date()) {
        check(now: now)
        if deadline != nil { log.append(event()) }
    }

    private func clear() {
        deadline = nil
        for url in [path, path.appendingPathExtension("previous")] {
            // Unlink files only. A directory at this location never belongs to the log.
            _ = unlink(url.path)
        }
    }
}
