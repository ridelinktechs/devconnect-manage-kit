@testable import DevConnect
import XCTest

final class PerformanceMonitorTests: XCTestCase {
    func testSamplersReadThisProcess() throws {
        let footprint = try XCTUnwrap(PerformanceMonitor.footprintMB(), "task_vm_info answered")
        XCTAssertGreaterThan(footprint, 1)
        let before = PerformanceMonitor.cpuSeconds()
        var sink = 0.0
        for i in 0..<2_000_000 { sink += sqrt(Double(i)) }
        XCTAssertGreaterThan(sink, 0)
        XCTAssertGreaterThan(PerformanceMonitor.cpuSeconds(), before)
    }
}
