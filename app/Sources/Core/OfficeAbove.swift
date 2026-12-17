// The text before the caret in Microsoft Office documents, read narrowly and within a time budget.
import Foundation

public enum OfficeAbove {
    public static let apps: Set<String> = ["com.microsoft.Word", "com.microsoft.Powerpoint", "com.microsoft.Excel"]
    public static let budget: TimeInterval = 0.1
    public static let strikes = 3
    public static let quietBefore: TimeInterval = 0.3
    public static let registerWait: TimeInterval = 0.25
    public static let registerTries = 3
    public static let registerSpacing: TimeInterval = 1

    public static func registerAgain(tries: Int, since: TimeInterval) -> Bool {
        tries < registerTries && since >= registerSpacing
    }
    public static let webMarks: Set<String> = ["AXDOMIdentifier", "AXDOMClassList", "AXEditableAncestor",
                                               "AXHighestEditableAncestor", "AXFocusableAncestor"]

    public static func document(role: String?, subrole: String?, names: [String]) -> Bool {
        guard role == "AXTextArea", !AboveText.secure(role: role, subrole: subrole),
              names.contains("AXSelectedTextRange") else { return false }
        return !names.contains { webMarks.contains($0) }
    }

    public static func plan(landed: Bool, again: Bool, scroll: Bool, stopped: Bool, inFront: @autoclosure () -> Bool,
                            secureInput: @autoclosure () -> Bool) -> String? {
        if !landed && !again { return "not-asked" }
        if scroll { return "scroll" }
        if stopped { return "stopped" }
        if !inFront() { return "not-front" }
        if secureInput() { return "secure-input" }
        return nil
    }

    public static func box(_ box: AboveBox, sinceTextKey: TimeInterval) -> AboveBox {
        box == .read && sinceTextKey < quietBefore ? .none : box
    }

    public static func abandoned(ms: Double, timedOut: Bool) -> Bool {
        timedOut || ms > budget * 1000
    }

    public static func read(_ focused: AboveNode, box: AboveBox, limit: Int = AboveText.limit, deadline: TimeInterval,
                            clock: () -> TimeInterval, wanted: () -> Bool = { true }) -> AboveRead {
        var r = AboveRead()
        r.fieldRole = "AXTextArea"
        r.keepBox = box == .keep
        guard box == .read else { return r }
        var timedOut = false
        func wait() -> TimeInterval? {
            guard wanted() else { r.cancelled = true; return nil }
            let left = deadline - clock()
            guard left >= 0.002 else { timedOut = true; return nil }
            r.asks += 1
            return left
        }
        defer { r.timedOut = timedOut }
        r.boxPath = "nocaret"
        guard let w = wait(), let c = focused.caret(wait: w, timedOut: &timedOut) else {
            r.timedOut = timedOut
            return r
        }
        guard c.count > 0, c.location > 0 else {
            r.boxPath = c.count > 0 ? "start" : "empty"
            return r
        }
        let from = max(0, c.location - (limit + 200))
        r.boxPath = "unread"
        guard let w2 = wait(),
              let s = focused.string(NSRange(location: from, length: c.location - from), wait: w2, timedOut: &timedOut)
        else {
            r.timedOut = timedOut
            return r
        }
        r.boxPath = "range"
        let before = AboveText.tail(AboveText.plain(clean(s)), limit)
        r.before = before.isEmpty ? nil : before
        r.timedOut = timedOut
        return r
    }

    static func clean(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { $0.value < 0x20 && $0 != "\n" && $0 != "\t" }) else { return s }
        var out = String.UnicodeScalarView()
        var code = false
        for u in s.unicodeScalars {
            switch u.value {
            case 0x13: code = true
            case 0x14, 0x15: code = false
            case _ where code: break
            case 0x0B, 0x0C, 0x0E, 0x07, 0x0D: out.append("\n")
            case 0x1E: out.append("-")
            case 0x0A, 0x09: out.append(u)
            case 0..<0x20: break
            default: out.append(u)
            }
        }
        return String(out)
    }

    public struct Window: Equatable {
        public var layer: Int
        public var owner: Int32
        public var width: Double
        public var height: Double
        public var onScreen: Bool
        public var alpha: Double

        public init(layer: Int, owner: Int32, width: Double, height: Double, onScreen: Bool = true, alpha: Double = 1) {
            self.layer = layer
            self.owner = owner
            self.width = width
            self.height = height
            self.onScreen = onScreen
            self.alpha = alpha
        }
    }

    public static func inFront(_ pid: Int32, windows: [Window], panelHosts: Set<Int32>) -> Bool {
        blocker(pid, windows: windows, panelHosts: panelHosts) == nil
    }

    public enum Blocker: Equatable {
        case panel(Int32)
        case window(Int32)
        case noWindow
    }

    public static func blocker(_ pid: Int32, windows: [Window], panelHosts: Set<Int32>) -> Blocker? {
        for w in windows {
            if w.layer == 0 { return w.owner == pid ? nil : .window(w.owner) }
            if w.owner != pid, panelHosts.contains(w.owner), w.onScreen, w.alpha >= 0.9, w.layer != 25,
               w.width >= 200, w.height >= 30 { return .panel(w.owner) }
        }
        return .noWindow
    }

    public final class Strikes<E> {
        public private(set) var count = 0
        public private(set) var stopped = false
        private var on: E?
        private let same: (E, E) -> Bool

        public init(same: @escaping (E, E) -> Bool) { self.same = same }

        @discardableResult public func record(_ e: E?, over: Bool) -> Bool {
            if let e {
                if let o = on, !same(o, e) { count = 0 }
                on = e
            }
            guard over else { count = 0; return false }
            count += 1
            guard !stopped, count >= OfficeAbove.strikes else { return false }
            stopped = true
            return true
        }

        public func focus(_ e: E) {
            if let o = on, same(o, e) { return }
            on = e
            count = 0
            stopped = false
        }

        public func clear() {
            on = nil
            count = 0
            stopped = false
        }
    }
}
