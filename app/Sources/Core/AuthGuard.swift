// Where macOS asks for a password or a sign-in, in password managers, and where a terminal itself asks for a
// password (sudo, ssh, git, passwd), keys pass through untouched: nothing is decoded, read or learned.
import Foundation

public enum AuthGuard {
    public static let apps: Set<String> = [
        "com.apple.loginwindow", "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
        "com.apple.CoreAuthentication.UIAgent", "com.apple.ScreenSaver.Engine",
    ]

    public static let ownerNames: Set<String> = ["loginwindow", "SecurityAgent", "coreautha", "ScreenSaverEngine"]

    public enum Reason: String {
        case secureInput = "secure-input"
        case locked
        case terminalPassword = "terminal-password"
        case secureField = "secure-field"
        case window
        case passwordManager = "password-manager"
    }

    public static func why(secureInput: Bool, locked: Bool, authWindow: Bool, secureField: Bool = false) -> Reason? {
        if secureInput { return .secureInput }
        if secureField { return .secureField }
        if locked { return .locked }
        if authWindow { return .window }
        return nil
    }

    public struct Window: Equatable {
        public var layer: Int
        public var pid: Int32
        public var name: String?

        public init(layer: Int, pid: Int32, name: String?) {
            self.layer = layer
            self.pid = pid
            self.name = name
        }
    }

    @inline(__always)
    public static func isAuth(layer: Int, pid: Int32, name: String?, authPids: Set<Int32>) -> Bool {
        layer >= 0 && (authPids.contains(pid) || name.map { ownerNames.contains($0) } == true)
    }

    public static func authWindowUp(_ windows: [Window], authPids: Set<Int32>) -> Bool {
        for w in windows {
            if isAuth(layer: w.layer, pid: w.pid, name: w.name, authPids: authPids) { return true }
            if w.layer == 0 { return false }
        }
        return false
    }
}

public enum PasswordTTY {
    public static func waits(_ t: termios) -> Bool {
        t.c_lflag & tcflag_t(ICANON) != 0 && t.c_lflag & tcflag_t(ECHO) == 0
    }

    public static func waiting(under root: pid_t?, uid: uid_t = getuid()) -> Bool {
        ttys(uid: uid, under: root).contains { waits(device: $0, uid: uid) }
    }

    public static func looks(under root: pid_t?, watched: Set<dev_t>, uid: uid_t = getuid())
        -> (waiting: Set<dev_t>, looks: [dev_t: PasswordLines.Look]) {
        var out: [dev_t: PasswordLines.Look] = [:]
        var waiting = Set<dev_t>()
        for d in ttys(uid: uid, under: root) {
            guard let l = look(device: d, uid: uid) else { continue }
            out[d] = l
            if l.waits { waiting.insert(d) }
        }
        for d in watched where out[d] == nil { out[d] = look(device: d, uid: uid) }
        return (waiting, out)
    }

    private static let noDevice = dev_t(-1)

    public struct Proc {
        public var pid: pid_t, ppid: pid_t, uid: uid_t, tty: dev_t
        public var emacs: Bool
        public init(pid: pid_t, ppid: pid_t, uid: uid_t, tty: dev_t, emacs: Bool = false) {
            self.pid = pid; self.ppid = ppid; self.uid = uid; self.tty = tty; self.emacs = emacs
        }
    }

    public static func emacsName(_ raw: UnsafeRawBufferPointer) -> Bool {
        let name = raw.prefix { $0 != 0 }.map { $0 >= 65 && $0 <= 90 ? $0 | 0x20 : $0 }
        return name.starts(with: "emacs".utf8) || name.elementsEqual("aquamacs".utf8)
    }

    public static func processes() -> [Proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 64)
        size = procs.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 3, &procs, &size, nil, 0) == 0 else { return [] }
        return procs.prefix(min(procs.count, size / MemoryLayout<kinfo_proc>.stride)).map { p in
            Proc(pid: p.kp_proc.p_pid, ppid: p.kp_eproc.e_ppid, uid: p.kp_eproc.e_ucred.cr_uid, tty: p.kp_eproc.e_tdev,
                 emacs: withUnsafeBytes(of: p.kp_proc.p_comm) { emacsName($0) })
        }
    }

    public static func ttys(uid: uid_t, under root: pid_t?) -> Set<dev_t> {
        ttys(processes(), uid: uid, under: root, session: { getsid($0) })
    }

    public static func ttys(_ procs: [Proc], uid: uid_t, under root: pid_t?, session: (pid_t) -> pid_t) -> Set<dev_t> {
        var parent: [pid_t: pid_t] = [:]
        var emacs = Set<pid_t>()
        for p in procs {
            parent[p.pid] = p.ppid
            if p.emacs { emacs.insert(p.pid) }
        }
        let held = procs.filter { $0.tty != noDevice && $0.uid == uid }
        var ofEmacs = Set<dev_t>()
        if !emacs.isEmpty {
            for h in held {
                let leader = session(h.pid)
                if leader > 0, let up = parent[leader], emacs.contains(up) { ofEmacs.insert(h.tty) }
            }
        }
        func descends(_ pid: pid_t, from root: pid_t) -> Bool {
            var p = pid
            for _ in 0..<64 {
                if p == root { return true }
                guard let q = parent[p], q > 0, q != p else { return false }
                p = q
            }
            return false
        }
        var out = Set<dev_t>()
        for h in held where !ofEmacs.contains(h.tty) && (root.map({ descends(h.pid, from: $0) }) ?? true) { out.insert(h.tty) }
        return out
    }

    public static func waits(device: dev_t, uid: uid_t) -> Bool {
        look(device: device, uid: uid)?.waits ?? false
    }

    public static func look(device: dev_t, uid: uid_t) -> PasswordLines.Look? {
        guard let name = devname(device, S_IFCHR) else { return nil }
        let path = "/dev/" + String(cString: name)
        var st = stat()
        guard stat(path, &st) == 0, st.st_mode & S_IFMT == S_IFCHR, st.st_rdev == device, st.st_uid == uid else { return nil }
        let fd = open(path, O_RDONLY | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var t = termios()
        guard tcgetattr(fd, &t) == 0 else { return nil }
        return PasswordLines.Look(waits: waits(t), read: Int64(st.st_atimespec.tv_sec) * 1_000_000_000 + Int64(st.st_atimespec.tv_nsec))
    }
}

public struct PasswordLines {
    public struct Look: Equatable {
        public var waits: Bool
        public var read: Int64
        public init(waits: Bool, read: Int64) { self.waits = waits; self.read = read }
    }

    public private(set) var ignored: Set<dev_t> = []
    public private(set) var atLine: Set<dev_t> = []
    public private(set) var pending = false
    private var stamp: [dev_t: Int64] = [:]

    public init() {}

    public var watched: Set<dev_t> { pending ? atLine.union(ignored) : ignored }

    public mutating func first(waiting: Set<dev_t>, looks: [dev_t: Look]) -> Bool {
        func idle(_ d: dev_t) -> Bool { looks[d].map { $0.waits && stamp[d] == $0.read } ?? false }
        if pending { ignored.formUnion(atLine.filter(idle)) }
        ignored = ignored.filter(idle)
        pending = false
        atLine = waiting.subtracting(ignored)
        stamp = [:]
        for d in atLine.union(ignored) { stamp[d] = looks[d]?.read }
        return !atLine.isEmpty
    }

    public mutating func lineEnded() { pending = !atLine.isEmpty }

    public mutating func dropped() { if !pending { atLine = [] } }
}
