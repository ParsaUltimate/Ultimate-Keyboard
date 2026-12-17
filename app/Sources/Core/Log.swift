// The log: fixed event names and numbers only, never text or app names (~/Library/Logs/Naimer Keyboard).
import Foundation

enum Log {
    static var url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/Naimer Keyboard/core.log")
    static var enabled = true
    private static let queue = DispatchQueue(label: "homerow.log")
    private static let stamp: ISO8601DateFormatter = ISO8601DateFormatter()

    static func event(_ name: StaticString, _ fields: [(String, Double)] = []) {
        let f = fields.map { "\(fieldName($0.0))=\(String(format: "%.1f", $0.1))" }.joined(separator: " ")
        write("\(name)" + (f.isEmpty ? "" : " " + f))
    }

    static func fieldName(_ k: String) -> String {
        let ok = k.count <= 120 && !k.isEmpty && k.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        return ok ? k : "other"
    }

    static func errorType(_ name: String) {
        let ok = name.count <= 40 && !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        write("error type=" + (ok ? name : "other"))
    }

    static func drain() { queue.sync {} }

    private static func write(_ line: String) {
        guard enabled else { return }
        let text = stamp.string(from: Date()) + " " + line + "\n"
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
                let old = url.appendingPathExtension("1")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                do { try h.seekToEnd(); try h.write(contentsOf: Data(text.utf8)) } catch {}
                try? h.close()
            } else {
                try? text.data(using: .utf8)!.write(to: url)
            }
        }
    }

    final class Changed {
        let every: Int
        let event: StaticString
        private var words = 0, rotated = 0, retyped = 0, both = 0
        var onLine: (([(String, Double)]) -> Void)?
        init(every: Int = 200, event: StaticString = "word-changed") { self.every = every; self.event = event }
        func note(_ name: String) {
            switch name {
            case "word-changed-rotated": rotated += 1
            case "word-changed-retyped": retyped += 1
            case "word-changed-both": both += 1
            case "word-settled":
                words += 1
                if words >= every {
                    let f: [(String, Double)] = [("words", Double(words)), ("changed", Double(rotated + retyped + both)),
                                                 ("rotated", Double(rotated + both)), ("retyped", Double(retyped + both))]
                    Log.event(event, f)
                    words = 0; rotated = 0; retyped = 0; both = 0
                    onLine?(f)
                }
            default: break
            }
        }
    }

    final class Latency {
        private var ms: [Double] = []
        private var late = 0
        let every: Int
        let event: StaticString
        var onFlush: ((_ late: Int, _ keys: Int) -> Void)?
        init(every: Int = 200, event: StaticString = "key-to-text") { self.every = every; self.event = event }
        func add(_ v: Double, late l: Bool) {
            ms.append(v)
            if l { late += 1 }
            if ms.count >= every { flush() }
        }
        func flush() {
            guard !ms.isEmpty else { return }
            let s = ms.sorted()
            Log.event(event, [("keys", Double(s.count)), ("p50_ms", s[s.count / 2]),
                                      ("p95_ms", s[min(s.count - 1, s.count * 95 / 100)]), ("max_ms", s.last!),
                                      ("late", Double(late))])
            let (l, n) = (late, s.count)
            ms = []
            late = 0
            onFlush?(l, n)
        }
    }
}
