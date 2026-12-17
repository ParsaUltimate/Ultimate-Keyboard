// Memory figures for the log, for the app and its decoder.
import Darwin

enum Memory {
    struct Process {
        var footprintMB: Double
        var residentMB: Double
        var pageins: UInt64
        var notResidentMB: Double { max(0, footprintMB - residentMB) }
    }

    struct System {
        var swapUsedMB: Double
        var pressure: Int
        var swapins: UInt64
        var decompressions: UInt64
    }

    static func process(_ pid: Int32) -> Process? {
        var ri = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &ri) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard rc == 0 else { return nil }
        return Process(footprintMB: Double(ri.ri_phys_footprint) / 1_048_576, residentMB: Double(ri.ri_resident_size) / 1_048_576,
                       pageins: ri.ri_pageins)
    }

    static func children(of pid: Int32) -> [(pid: Int32, start: UInt64)] {
        var buf = [Int32](repeating: 0, count: 64)
        let n = buf.withUnsafeMutableBytes { proc_listchildpids(pid, $0.baseAddress, Int32($0.count)) }
        guard n > 0 else { return [] }
        return buf.prefix(Int(min(n, 64))).compactMap { c in c > 0 ? startTime(c).map { (c, $0) } : nil }
    }

    static func startTime(_ pid: Int32) -> UInt64? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbi_start_tvsec &* 1_000_000 &+ info.pbi_start_tvusec
    }

    private static let host = mach_host_self()

    static func system() -> System {
        var sw = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let swapUsed = sysctlbyname("vm.swapusage", &sw, &size, nil, 0) == 0 ? Double(sw.xsu_used) / 1_048_576 : -1
        var level: Int32 = 0
        var lsize = MemoryLayout<Int32>.size
        let pressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lsize, nil, 0) == 0 ? Int(level) : -1
        var vm = vm_statistics64()
        var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let hr = withUnsafeMutablePointer(to: &vm) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) }
        }
        return System(swapUsedMB: swapUsed, pressure: pressure, swapins: hr == KERN_SUCCESS ? vm.swapins : 0,
                      decompressions: hr == KERN_SUCCESS ? vm.decompressions : 0)
    }
}
