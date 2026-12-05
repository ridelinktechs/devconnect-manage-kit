@testable import DevConnect
import DevConnectSignals
import XCTest

final class CrashReporterTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("dc-crash-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testExceptionRecordRoundTrip() throws {
        CrashReporter.writeException(name: "NSInvalidArgumentException", reason: "boom", stack: ["0 App", "1 UIKit"], in: directory)
        XCTAssertTrue(CrashReporter.pendingReports(in: directory).isEmpty, "the current record is only reported next run")

        CrashReporter.collect(in: directory)
        let reports = CrashReporter.pendingReports(in: directory)
        XCTAssertEqual(reports.count, 1)
        let payload = try XCTUnwrap(reports.first?.payload)
        XCTAssertEqual(payload["platform"] as? String, "ios")
        XCTAssertEqual(payload["severity"] as? String, "fatal")
        XCTAssertEqual(payload["source"] as? String, "uncaught_exception")
        XCTAssertEqual(payload["message"] as? String, "NSInvalidArgumentException: boom")
        XCTAssertEqual(payload["stackTrace"] as? String, "0 App\n1 UIKit")

        reports.forEach(CrashReporter.remove)
        XCTAssertTrue(CrashReporter.pendingReports(in: directory).isEmpty)
    }

    func testSignalRecordRoundTrip() throws {
        CrashReporter.currentFile(in: directory).path.withCString { dc_signals_write_record($0, SIGSEGV) }
        CrashReporter.collect(in: directory)
        let payload = try XCTUnwrap(CrashReporter.pendingReports(in: directory).first?.payload)
        XCTAssertEqual(payload["severity"] as? String, "crash")
        XCTAssertEqual(payload["source"] as? String, "signal")
        XCTAssertEqual(payload["message"] as? String, "Fatal signal SIGSEGV (11)")
        XCTAssertTrue((payload["stackTrace"] as? String ?? "").hasPrefix("0x"))
        let crashedAt = (payload["metadata"] as? [String: Any])?["crashedAt"] as? Int64 ?? 0
        XCTAssertEqual(Double(crashedAt) / 1000, Date().timeIntervalSince1970, accuracy: 60)
    }

    func testTheExceptionRecordWinsOverTheAbortThatFollows() throws {
        CrashReporter.writeException(name: "NSRangeException", reason: "index", stack: [], in: directory)
        CrashReporter.currentFile(in: directory).path.withCString { dc_signals_write_record($0, SIGABRT) }
        CrashReporter.collect(in: directory)
        let payload = try XCTUnwrap(CrashReporter.pendingReports(in: directory).first?.payload)
        XCTAssertEqual(payload["message"] as? String, "NSRangeException: index")
    }

    func testUnreadableRecordsAreDropped() throws {
        try Data("garbage".utf8).write(to: directory.appendingPathComponent("pending-1.crash"))
        XCTAssertTrue(CrashReporter.pendingReports(in: directory).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("pending-1.crash").path))
    }
}
