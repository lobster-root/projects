import Foundation
import Darwin

/// Лічильники процесора від старту Mac: скільки тіків він працював і скільки всього минуло.
struct CPUTicks: Codable {
    var user: UInt32, system: UInt32, idle: UInt32, nice: UInt32

    static func now() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks // порядок: user, system, idle, nice
        return CPUTicks(user: t.0, system: t.1, idle: t.2, nice: t.3)
    }

    /// Завантаженість між двома замірами. nil, якщо Mac перезавантажили (лічильники скинулись).
    static func load(from a: CPUTicks, to b: CPUTicks) -> CPULoad? {
        guard b.user >= a.user, b.system >= a.system, b.idle >= a.idle, b.nice >= a.nice else { return nil }
        let user = Double(b.user - a.user) + Double(b.nice - a.nice)
        let system = Double(b.system - a.system)
        let total = user + system + Double(b.idle - a.idle)
        return total > 0 ? CPULoad(user: user / total, system: system / total) : nil
    }
}

/// Частки 0...1 від потужності всіх ядер разом.
struct CPULoad: Codable, Equatable {
    var user: Double    // програми
    var system: Double  // ядро macOS
    var total: Double { user + system }
    static let cores = ProcessInfo.processInfo.processorCount
    var busyCores: Double { total * Double(Self.cores) }
}

/// Оперативна пам'ять. «Зайнято» рахуємо як «Мониторинг системы»: програми + система + стиснута.
struct MemoryUsage {
    var total: UInt64, used: UInt64

    static func now() -> MemoryUsage? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let apps = UInt64(vm.internal_page_count) - min(UInt64(vm.purgeable_count), UInt64(vm.internal_page_count))
        let pages = apps + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
        return MemoryUsage(total: ProcessInfo.processInfo.physicalMemory, used: pages * UInt64(getpagesize()))
    }
}

struct DiskUsage {
    var total: Int64, free: Int64
    var used: Int64 { max(0, total - free) }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func now() -> DiskUsage? {
        let url = URL(fileURLWithPath: "/System/Volumes/Data")
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                                        .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity else { return nil }
        // «Important usage» — та сама цифра, що у Finder: враховує місце, яке macOS може звільнити сама.
        let important = v.volumeAvailableCapacityForImportantUsage ?? 0
        let free = important > 0 ? important : Int64(v.volumeAvailableCapacity ?? 0)
        return DiskUsage(total: Int64(total), free: free)
    }
}

/// CPU для віджета: середнє від попереднього оновлення, щоб не ловити сплеск від запуску самого віджета.
enum WidgetCPU {
    private struct Saved: Codable { var ticks: CPUTicks; var date: Date; var load: CPULoad }
    private static let key = "cpu"
    private static let lock = NSLock()

    static func read() -> CPULoad? {
        lock.lock(); defer { lock.unlock() }
        let store = UserDefaults.standard
        let saved = store.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        // Кілька віджетів оновлюються майже разом: нехай показують одне число.
        if let saved, (0..<20).contains(Date().timeIntervalSince(saved.date)) { return saved.load }

        guard let now = CPUTicks.now() else { return nil }
        var end = now
        var load = saved.flatMap { CPUTicks.load(from: $0.ticks, to: now) }
        if load == nil { // перший запуск або перезавантаження: короткий замір
            Thread.sleep(forTimeInterval: 1)
            guard let later = CPUTicks.now() else { return nil }
            end = later
            load = CPUTicks.load(from: now, to: later)
        }
        if let load, let data = try? JSONEncoder().encode(Saved(ticks: end, date: Date(), load: load)) {
            store.set(data, forKey: key)
        }
        return load
    }
}
