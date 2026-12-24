import Foundation
import Darwin

@MainActor
final class SystemStats: ObservableObject {
    static let shared = SystemStats()

    @Published private(set) var cpu: Double = 0
    @Published private(set) var memoryUsed: Double = 0
    @Published private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var diskUsed: Double = 0
    @Published private(set) var diskTotal: Double = 1
    @Published private(set) var cpuHistory: [Double] = Array(repeating: 0, count: 40)
    /// nil when this Mac doesn't expose the sensor.
    @Published private(set) var gpu: Double?
    @Published private(set) var gpuHistory: [Double] = Array(repeating: 0, count: 40)
    @Published private(set) var gpuTemp: Double?
    @Published private(set) var cpuTemp: Double?
    /// macOS's own verdict on heat; it slows the chip from `.serious` up.
    @Published private(set) var thermalState = ProcessInfo.processInfo.thermalState

    private let sensors = Sensors()
    private let sensorQueue = DispatchQueue(label: "app.lintel.sensors", qos: .utility)
    private var diskChecked = Date.distantPast
    private var previous: [UInt32]?
    private var timer: Timer?

    func start() {
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    private func sample() {
        if let c = cpuUsage() {
            cpu = c
            cpuHistory.removeFirst()
            cpuHistory.append(c)
        }
        memoryUsed = memoryUsage()
        // Slow to ask for and slow to change, so not on every tick.
        if diskChecked.timeIntervalSinceNow < -30,
           let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
           let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage {
            diskChecked = Date()
            diskTotal = Double(total)
            diskUsed = Double(total) - Double(free)
        }
        thermalState = ProcessInfo.processInfo.thermalState
        sensorQueue.async { [sensors] in
            let r = sensors.read()
            Task { @MainActor [weak self] in self?.apply(r) }
        }
    }

    private func apply(_ r: Sensors.Reading) {
        gpu = r.gpuLoad
        gpuHistory.removeFirst()
        gpuHistory.append(r.gpuLoad ?? 0)
        gpuTemp = r.gpuTemp
        cpuTemp = r.cpuTemp
    }

    private func cpuUsage() -> Double? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        let ticks = (0..<Int(infoCount)).map { UInt32(bitPattern: info[$0]) }
        defer { previous = ticks }
        guard let prev = previous, prev.count == ticks.count else { return nil }
        var busy: UInt64 = 0, total: UInt64 = 0
        let states = Int(CPU_STATE_MAX)
        for cpu in 0..<Int(count) {
            for s in 0..<states {
                let d = UInt64(ticks[cpu * states + s] &- prev[cpu * states + s])
                total += d
                if s != Int(CPU_STATE_IDLE) { busy += d }
            }
        }
        return total == 0 ? 0 : Double(busy) / Double(total)
    }

    private func memoryUsage() -> Double {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let page = Double(vm_kernel_page_size)
        let used = Double(stats.active_count + stats.wire_count + stats.compressor_page_count) * page
        return used
    }
}
