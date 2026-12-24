import Foundation
import IOKit

/// Reads GPU load and chip temperatures without admin rights. Used from one serial queue.
///
/// Temperatures come from the System Management Controller. On Apple silicon the keys
/// starting `Tg` sit on the GPU and `Tp`/`Te` on the CPU cores.
final class Sensors: @unchecked Sendable {
    struct Reading {
        var gpuLoad: Double?
        var gpuTemp: Double?
        var cpuTemp: Double?
    }

    private var connection: io_connect_t = 0
    private var gpuKeys: [UInt32] = []
    private var cpuKeys: [UInt32] = []
    private var ready = false

    /// Demo override, e.g. LINTEL_DEMO_SENSORS="0.97,108,88" (GPU load, GPU °C, CPU °C).
    private let demo: [Double]? = ProcessInfo.processInfo.environment["LINTEL_DEMO_SENSORS"]
        .map { $0.split(separator: ",").compactMap { Double($0) } }
        .flatMap { $0.count == 3 ? $0 : nil }

    func read() -> Reading {
        if let demo { return Reading(gpuLoad: demo[0], gpuTemp: demo[1], cpuTemp: demo[2]) }
        if !ready { ready = true; discover() }
        return Reading(gpuLoad: gpuLoad(), gpuTemp: hottest(gpuKeys), cpuTemp: hottest(cpuKeys))
    }

    private func gpuLoad() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any],
                  let load = (stats["Device Utilization %"] as? NSNumber)?.doubleValue else { continue }
            best = max(best ?? 0, min(1, load / 100))
        }
        return best
    }

    /// The hottest sensor is the one that decides when the chip slows down.
    private func hottest(_ keys: [UInt32]) -> Double? {
        keys.compactMap(value).filter { $0 > 10 && $0 < 130 }.max()
    }

    // MARK: SMC

    private enum Command: UInt8 { case read = 5, keyAtIndex = 8, keyInfo = 9 }
    // Byte offsets in the controller's 80-byte request/response block.
    private enum Offset { static let size = 28, type = 32, result = 40, command = 42, index = 44, data = 48 }

    private func discover() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS,
              let count = call(.read, key: Self.code("#KEY"), size: 4) else { return }
        let total = count[Offset.data..<Offset.data + 4].reduce(0) { $0 << 8 | Int($1) }
        for i in 0..<total {
            guard let out = call(.keyAtIndex, index: UInt32(i)) else { continue }
            let key = Self.uint32(out, 0)
            let isGPU = key >> 16 == Self.code("Tg"), isCPU = [Self.code("Tp"), Self.code("Te")].contains(key >> 16)
            guard isGPU || isCPU, let info = call(.keyInfo, key: key), Self.uint32(info, Offset.type) == Self.code("flt ") else { continue }
            if isGPU { gpuKeys.append(key) } else { cpuKeys.append(key) }
        }
    }

    private func value(_ key: UInt32) -> Double? {
        call(.read, key: key, size: 4).map { Double(Float(bitPattern: Self.uint32($0, Offset.data))) }
    }

    private func call(_ command: Command, key: UInt32 = 0, size: UInt32 = 0, index: UInt32 = 0) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: 80), output = input
        var length = output.count
        func put(_ v: UInt32, at o: Int) { withUnsafeBytes(of: v) { input.replaceSubrange(o..<o + 4, with: $0) } }
        put(key, at: 0); put(size, at: Offset.size); put(index, at: Offset.index)
        input[Offset.command] = command.rawValue
        guard IOConnectCallStructMethod(connection, 2, input, input.count, &output, &length) == KERN_SUCCESS,
              output[Offset.result] == 0 else { return nil }
        return output
    }

    private static func uint32(_ b: [UInt8], _ offset: Int) -> UInt32 {
        b.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }

    private static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
}
