import XCTest
@testable import CodexModelBar

final class SelectionTraceTests: XCTestCase {
    func testDisabledExpiryRelaunchAndManualClear() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(timeIntervalSince1970: 100)
        let marker = folder.appendingPathComponent("selection-trace.json")
        let log = folder.appendingPathComponent("selection-trace.log")
        let older = log.appendingPathExtension("previous")
        func open(_ date: Date) -> SelectionTrace { .init(directory: folder, build: "31", now: date) }
        XCTAssertNil(open(now).deadline)
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path))
        let data = Data(#"{"build":"31","expires":200}"#.utf8)
        try data.write(to: marker)
        let trace = open(now)
        trace.record("request=1", now: now)
        XCTAssertTrue(try String(contentsOf: log).contains("request=1"))
        XCTAssertEqual(trace.deadline, open(now.addingTimeInterval(50)).deadline)
        try data.write(to: older)
        trace.record("late", now: now.addingTimeInterval(100))
        XCTAssertNil(trace.deadline)
        XCTAssertNil(open(now.addingTimeInterval(110)).deadline)
        for url in [log, older] { XCTAssertFalse(FileManager.default.fileExists(atPath: url.path)) }
        let stopped = open(now)
        try FileManager.default.removeItem(at: marker)
        stopped.check(now: now)
        XCTAssertNil(stopped.deadline)
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path))
    }
}
