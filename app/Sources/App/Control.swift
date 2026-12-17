// The commands of the naimer-keyboard tool (on, off, status) reach the running app through a local Mach message port.
import Foundation

enum Control {
    static let portName = "com.jacknaimer.naimer-keyboard.control" as CFString

    static func serve(_ handle: @escaping (String) -> String) -> CFMessagePort? {
        final class Box { let f: (String) -> String; init(_ f: @escaping (String) -> String) { self.f = f } }
        let box = Unmanaged.passRetained(Box(handle))
        var context = CFMessagePortContext(version: 0, info: box.toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: CFMessagePortCallBack = { _, _, data, info in
            guard let info, let data else { return nil }
            let f = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().f
            let cmd = String(decoding: data as Data, as: UTF8.self)
            let answer = f(cmd)
            return Unmanaged.passRetained(Data(answer.utf8) as CFData)
        }
        var shouldFree: DarwinBoolean = false
        var made = CFMessagePortCreateLocal(nil, portName, callback, &context, &shouldFree)
        let until = Date().addingTimeInterval(5)
        while made == nil && Date() < until {
            usleep(200_000)
            made = CFMessagePortCreateLocal(nil, portName, callback, &context, &shouldFree)
        }
        guard let port = made else {
            if listening {
                Log.event("app-second-copy-ended")
                Log.drain()
                exit(0)
            }
            return nil
        }
        let source = CFMessagePortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return port
    }

    enum Reply {
        case answer(String)
        case noCopy
        case noAnswer
    }

    static func request(_ cmd: String, timeout: TimeInterval) -> Reply {
        guard let port = CFMessagePortCreateRemote(nil, portName) else { return .noCopy }
        var reply: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(port, 0, Data(cmd.utf8) as CFData, timeout, timeout,
                                              CFRunLoopMode.defaultMode.rawValue, &reply)
        guard status == kCFMessagePortSuccess, let data = reply?.takeRetainedValue() else {
            CFMessagePortInvalidate(port)
            return .noAnswer
        }
        return .answer(String(decoding: data as Data, as: UTF8.self))
    }

    static var listening: Bool {
        guard let port = CFMessagePortCreateRemote(nil, portName) else { return false }
        CFMessagePortInvalidate(port)
        return true
    }

    static func send(_ cmd: String, timeout: TimeInterval = 3) -> String? {
        if case let .answer(a) = request(cmd, timeout: timeout) { return a }
        return nil
    }
}
