// A terminal's input box as a second source of truth. Naimer Keyboard does not use it: no app is on its list and its
// reader answers nothing.
import Foundation

public enum TermBox {
    public static let apps: Set<String> = []
    public static let timeout: TimeInterval = 0.25
    public static let lostAfter: TimeInterval = 0.3

    public enum Answer: Equatable {
        case box(BarRead, pane: String, doubt: Int?)
        case none
        case unread
    }

    public static func parse(_ data: Data) -> Answer {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let box = o["box"] as? Bool
        else { return .unread }
        guard box else { return .none }
        guard let before = o["before"] as? String, let after = o["after"] as? String, let pane = o["pane"] as? String,
              !pane.isEmpty else { return .unread }
        let b = Array(before)
        let read = BarRead(before: b, after: Array(after), whole: o["whole"] as? Bool ?? false)
        var doubt: Int?
        if o["guessed"] is NSNull {
            doubt = b.count
        } else if let g = o["guessed"] as? [Any] {
            let offsets = g.compactMap { ($0 as? NSNumber)?.intValue }
            guard offsets.count == g.count else { return .unread }
            var scalars = 0
            var at: [Int] = []
            at.reserveCapacity(b.count)
            for c in b {
                at.append(scalars)
                scalars += c.unicodeScalars.count
            }
            for off in offsets where off >= 0 && off < scalars {
                let i = (at.lastIndex { $0 <= off }) ?? 0
                doubt = max(doubt ?? i, i)
            }
        } else if o["guessed"] != nil {
            return .unread
        }
        return .box(read, pane: pane, doubt: doubt)
    }

    public enum Step: Equatable {
        case keep
        case resync([Character])
    }
}

public final class BoxFollow {
    public struct Outcome: Equatable {
        public var seen: String
        public var step: TermBox.Step
        public var why: String?
        public var otherPane: Bool
    }

    public struct LookStart {
        public let stamp: Int
        let run: Int?
        let screen: [Character]
        let shifts: Int
    }

    public private(set) var pane: String?
    private var shifts = 0
    private var paneSince: String?
    private var run = -1
    private var anchor: [Character]?
    private var lostLooks = 0
    private var lostRest: [Character]??

    public init() {}

    public func leave() {
        pane = nil
        paneSince = nil
        run = -1
        anchor = nil
        lostLooks = 0
        lostRest = nil
    }

    public func shifted() {
        paneSince = nil
        shifts += 1
    }

    public func begins(bar: BarText, run: Int?, screen: [Character], now: TimeInterval) -> LookStart {
        LookStart(stamp: bar.begins(now: now), run: run, screen: screen, shifts: shifts)
    }

    public func answered(_ a: TermBox.Answer, bar: BarText, look: LookStart, run r: Int?, screen: [Character],
                         now: TimeInterval) -> Outcome {
        let stamp = look.stamp
        if (r ?? -1) != run {
            run = r ?? -1
            anchor = r == nil ? nil : bar.knownBefore
            lostLooks = 0
            lostRest = nil
        }
        let read: BarRead, p: String, doubt: Int?
        switch a {
        case .unread:
            let s = bar.answered(nil, stamp: stamp, other: false, now: now)
            return Outcome(seen: s == .stale ? "stale" : "unread", step: .keep, why: nil, otherPane: false)
        case .none:
            let fresh = stamp == bar.stamp
            bar.nowhere(stamp: stamp, now: now)
            return Outcome(seen: fresh ? "none" : "stale", step: .keep, why: nil, otherPane: false)
        case let .box(rd, pn, d):
            read = rd
            p = pn
            doubt = d
        }
        guard stamp == bar.stamp else {
            _ = bar.answered(read, stamp: stamp, other: false, now: now)
            var out = Outcome(seen: "stale", step: .keep, why: nil, otherPane: false)
            guard look.shifts == shifts else { return out }
            guard let lr = look.run, !look.screen.isEmpty else {
                if paneSince == nil { paneSince = p }
                return out
            }
            guard lr == r, let since = paneSince, since != p else { return out }
            paneSince = p
            if Self.ends(read.before, look.screen) { return out }
            let n = Self.reached(read, look.screen, doubt)
            let gone = look.screen.count - n
            guard screen.count >= gone, screen.prefix(gone).elementsEqual(look.screen.prefix(gone)) else { return out }
            pane = p
            anchor = nil
            lostLooks = 0
            lostRest = nil
            bar.moved(now: now)
            out.step = .resync(Array(screen.dropFirst(gone)))
            out.why = screen.count == gone ? "pane-ended" : "pane-rest"
            out.otherPane = true
            return out
        }
        let other = pane != nil && pane != p
        pane = p
        let switched = r != nil && !screen.isEmpty && paneSince != nil && paneSince != p
        let seen = bar.answered(read, stamp: stamp, other: other, now: now)
        var out = Outcome(seen: seen.rawValue, step: .keep, why: nil, otherPane: other)
        guard r != nil, !screen.isEmpty else {
            if paneSince == nil { paneSince = p }
            return out
        }
        let found = seen == .same || seen == .folded || seen == .placed
        defer { if let k = bar.knownBefore { anchor = k } }
        if switched {
            paneSince = p
            anchor = nil
            guard !found else { return out }
            let n = Self.reached(read, screen, doubt)
            out.step = .resync(Array(screen.suffix(n)))
            out.why = n == 0 ? "pane-ended" : "pane-rest"
            lostLooks = 0
            lostRest = nil
            return out
        }
        if paneSince == nil && found { paneSince = p }
        if seen == .taken {
            lostLooks = 0
            lostRest = nil
            guard doubt == nil, read.whole, read.before.count < screen.count,
                  screen.suffix(read.before.count).elementsEqual(read.before) else { return out }
            out.step = .resync(read.before)
            out.why = "taken"
            return out
        }
        var rest: [Character]?
        if let an = anchor, read.whole, read.before.count >= an.count, read.before.starts(with: an),
           doubt.map({ $0 < an.count }) ?? true {
            rest = Array(read.before.dropFirst(an.count))
        }
        guard !found, rest.map({ $0 != screen }) ?? (seen == .lost) else {
            lostLooks = 0
            lostRest = nil
            return out
        }
        lostLooks += 1
        defer { lostRest = .some(rest) }
        guard lostLooks >= 2, let last = lostRest, last == rest, bar.since(now) >= TermBox.lostAfter else { return out }
        out.step = .resync(rest ?? [])
        out.why = rest == nil ? "ended" : rest!.isEmpty ? "emptied" : "rest"
        return out
    }
}

extension BoxFollow {
    static func ends(_ a: [Character], _ b: [Character]) -> Bool {
        a.count >= b.count && a.suffix(b.count).elementsEqual(b)
    }

    static func reached(_ read: BarRead, _ screen: [Character], _ doubt: Int?) -> Int {
        var n = screen.count - 1
        while n > 0 {
            let from = read.before.count - n
            if from >= 0, doubt.map({ $0 < from }) ?? true, read.before[from...].elementsEqual(screen.suffix(n)) { return n }
            n -= 1
        }
        return 0
    }
}

public final class TermBoxClient {
    public init() {}

    public func look(done: @escaping (TermBox.Answer, Double) -> Void) {
        DispatchQueue.main.async { done(.unread, 0) }
    }

    func lookNow() -> TermBox.Answer { .unread }

    public func forget() {}
}
