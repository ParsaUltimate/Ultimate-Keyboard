// The names of the files a Finder window shows beside its search field, for a search typed there; in memory only.
import Foundation

public enum FileNames {
    public static let apps: Set<String> = ["com.apple.finder"]
    public static let most = 100
    public static let longest = 200

    static let tables: Set<String> = ["AXTable", "AXOutline"]
    static let texts: Set<String> = ["AXTextField", "AXStaticText"]

    public struct Read {
        public var names: [String] = []
        public var elements = 0
        public var fromRows = 0
        public var fromImages = 0
        public var fromLists = 0
        public var timedOut = false
        public var stopped: String?
        public var ms = 0.0
    }

    public static func read(_ window: AboveNode, most: Int = FileNames.most, elements: Int = 1500,
                            seconds: Double = 0.3, wait: TimeInterval = 0.05,
                            clock: () -> TimeInterval) -> Read {
        let t0 = clock()
        var out = Read()
        var seen = Set<String>()
        var late = false

        func add(_ name: String?) -> Bool {
            guard var n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return false }
            if n.count > longest { n = String(n.prefix(longest)) }
            guard seen.insert(n).inserted else { return false }
            out.names.append(n)
            return true
        }
        func firstText(_ n: AboveNode, depth: Int) -> String? {
            guard depth >= 0, let info = n.info(wait: wait, timedOut: &late) else { return nil }
            out.elements += 1
            if texts.contains(info.role) {
                return info.subrole == "AXSecureTextField" ? nil : n.shown(wait: wait, timedOut: &late)
            }
            for c in info.children {
                if let t = firstText(c, depth: depth - 1) { return t }
            }
            return nil
        }

        var queue: [(node: AboveNode, parent: String?)] = [(window, nil)]
        var i = 0
        while i < queue.count {
            if out.names.count >= most { out.stopped = "names"; break }
            if out.elements >= elements { out.stopped = "elements"; break }
            if clock() - t0 > seconds { out.stopped = "time"; break }
            let (n, parent) = queue[i]
            i += 1
            guard let info = n.info(wait: wait, timedOut: &late) else { continue }
            out.elements += 1
            switch info.role {
            case "AXRow":
                let first = info.children.first
                let name = first.flatMap { firstText($0, depth: 2) }
                if add(name) { out.fromRows += 1 }
                continue
            case "AXImage":
                if parent != "AXCell", add(n.title(wait: wait, timedOut: &late)) { out.fromImages += 1 }
                continue
            default:
                break
            }
            if parent == "AXList" {
                let name = texts.contains(info.role) ? n.shown(wait: wait, timedOut: &late)
                    : n.title(wait: wait, timedOut: &late) ?? firstText(n, depth: 2)
                if add(name) { out.fromLists += 1 }
                continue
            }
            var kids = info.children
            if tables.contains(info.role) || info.role == "AXList",
               let shown = n.visibleItems(role: info.role, wait: wait, timedOut: &late) {
                kids = shown
            }
            for c in kids { queue.append((c, info.role)) }
        }
        out.timedOut = late
        out.ms = ((clock() - t0) * 10_000).rounded() / 10
        return out
    }
}
