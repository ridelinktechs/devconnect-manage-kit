import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// `client:performance:metric`: FPS every 2 s (CADisplayLink), memory
/// footprint (task_vm_info) and process CPU every 5 s.
final class PerformanceMonitor {
    private var timer: DispatchSourceTimer?
    private var lastCPU: (cpu: TimeInterval, wall: Date)?
    #if canImport(UIKit)
    private var link: CADisplayLink?
    private var frames = 0
    private var windowStart: CFTimeInterval = 0
    #endif

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in self?.sample() }
        timer.resume()
        self.timer = timer
        #if canImport(UIKit)
        DispatchQueue.main.async {
            let link = CADisplayLink(target: FrameTarget(self), selector: #selector(FrameTarget.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        #endif
    }

    func stop() {
        timer?.cancel()
        timer = nil
        #if canImport(UIKit)
        DispatchQueue.main.async { self.link?.invalidate() }
        #endif
    }

    private func sample() {
        if let megabytes = Self.footprintMB() {
            DevConnect.reportPerformanceMetric("memory_usage", value: (megabytes * 10).rounded() / 10, label: "Memory footprint (MB)")
        }
        let now = Date()
        let cpu = Self.cpuSeconds()
        if let last = lastCPU, now > last.wall {
            let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
            let usage = min(100, max(0, (cpu - last.cpu) / now.timeIntervalSince(last.wall) / cores * 100))
            DevConnect.reportPerformanceMetric("cpu_usage", value: (usage * 10).rounded() / 10, label: "Process CPU (%)")
        }
        lastCPU = (cpu, now)
    }

    #if canImport(UIKit)
    fileprivate func tick(_ link: CADisplayLink) {
        if windowStart == 0 { windowStart = link.timestamp }
        frames += 1
        let elapsed = link.timestamp - windowStart
        guard elapsed >= 2 else { return }
        DevConnect.reportPerformanceMetric("fps", value: (Double(frames) / elapsed * 10).rounded() / 10, label: "UI FPS")
        frames = 0
        windowStart = link.timestamp
    }

    /// CADisplayLink keeps its target; this keeps the monitor weakly.
    private final class FrameTarget: NSObject {
        weak var monitor: PerformanceMonitor?

        init(_ monitor: PerformanceMonitor) {
            self.monitor = monitor
        }

        @objc func tick(_ link: CADisplayLink) {
            guard let monitor else {
                link.invalidate()
                return
            }
            monitor.tick(link)
        }
    }
    #endif

    /// The footprint Xcode's memory gauge shows.
    static func footprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : nil
    }

    /// User + system CPU time this process has used.
    static func cpuSeconds() -> TimeInterval {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> TimeInterval { TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }
}
