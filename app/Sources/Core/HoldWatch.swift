// Holding a home-row key for a moment types that key's own letter exactly.
import Foundation

struct HoldWatch {
    struct Held: Equatable {
        var keyCode: UInt16
        var stamp: Int
        var since: TimeInterval
    }

    enum NotPinned: Equatable {
        case previousDown
        case newKey
        case late
    }

    var holdTime: TimeInterval
    private(set) var held: Held?
    private(set) var done = false
    private(set) var aloneSince: TimeInterval?
    private var down: [UInt16: TimeInterval] = [:]
    private var homeDown: [UInt16: TimeInterval] = [:]
    private var press: [UInt16: (previousDown: Bool, newKey: Bool, looked: Bool, stamp: Int, pinned: Bool)] = [:]
    static let stale: TimeInterval = 2

    init(holdTime: TimeInterval) { self.holdTime = holdTime }

    private func othersDown(_ code: UInt16, at t: TimeInterval) -> Bool {
        down.contains { $0.key != code && t - $0.value < Self.stale }
    }

    mutating func keyDown(_ code: UInt16, stamp: Int?, at t: TimeInterval) {
        for k in press.keys where k != code { press[k]?.newKey = true }
        let previous = othersDown(code, at: t)
        down[code] = t
        if let stamp {
            homeDown[code] = t
            press[code] = (previous, false, false, stamp, false)
        } else {
            homeDown[code] = nil
            press[code] = nil
        }
        held = stamp.map { Held(keyCode: code, stamp: $0, since: t) }
        aloneSince = held != nil && !previous ? t : nil
        done = false
    }

    struct Released: Equatable {
        var duration: TimeInterval
        var notPinned: NotPinned?
        var stamp: Int
        var alone: Bool
        var pinned: Bool
    }

    mutating func keyUp(_ code: UInt16, at t: TimeInterval) -> Released? {
        down[code] = nil
        if held?.keyCode == code {
            held = nil
            aloneSince = nil
        } else if let h = held, aloneSince == nil, !othersDown(h.keyCode, at: t) {
            aloneSince = t
        }
        let p = press.removeValue(forKey: code)
        guard let s = homeDown.removeValue(forKey: code), let p else { return nil }
        let d = max(0, t - s)
        var why: NotPinned?
        if !p.looked, d >= holdTime - 0.0005 { why = p.newKey ? .newKey : p.previousDown ? .previousDown : .late }
        return Released(duration: d, notPinned: why, stamp: p.stamp, alone: !p.newKey, pinned: p.pinned)
    }

    mutating func pinned(_ code: UInt16) { press[code]?.pinned = true }

    var dueAt: TimeInterval? {
        guard held != nil, !done, let a = aloneSince else { return nil }
        return a + holdTime
    }

    mutating func due(at t: TimeInterval) -> Held? {
        guard let h = held, !done, let a = aloneSince, t - a >= holdTime - 0.0005 else { return nil }
        done = true
        press[h.keyCode]?.looked = true
        if othersDown(h.keyCode, at: t) { return nil }
        return h
    }

    func isHeld(_ code: UInt16) -> Bool { held?.keyCode == code }

    mutating func reset() {
        held = nil
        done = false
        aloneSince = nil
        down = [:]
        homeDown = [:]
        press = [:]
    }
}

struct LongPress: Equatable {
    static let from: TimeInterval = 0.12
    var ms: Int
    var alone: Bool
    var before: Bool
    var pinned: Bool

    init?(duration: TimeInterval, alone: Bool, before: Bool, pinned: Bool) {
        let tens = Int((duration * 100 + 1e-7).rounded(.down))
        guard tens >= 12 else { return nil }
        (ms, self.alone, self.before, self.pinned) = (min(tens, 100) * 10, alone, before, pinned)
    }

    func name(_ end: Typist.OwnLetter) -> String {
        "press-ms-\(ms >= 1000 ? "1000plus" : String(ms))-\(alone ? "alone" : "not-alone")-before-\(before ? "yes" : "no")-"
            + "\(pinned ? "pinned" : "not-pinned")-end-\(end.rawValue)"
    }
}

struct LongPresses {
    static let kept = 16
    static let waitingMost = 256
    private var waiting: [Int: LongPress] = [:]
    private var endedDown: [Int: Typist.OwnLetter] = [:]

    mutating func up(_ r: HoldWatch.Released, shows: @autoclosure () -> Bool?, watched: Bool) -> (count: String?, unwatch: Bool) {
        let early = endedDown.removeValue(forKey: r.stamp)
        guard r.duration * 100 + 1e-7 >= 12 else { return (nil, true) }
        let before = early.map { $0 == .yes } ?? shows() ?? false
        guard let p = LongPress(duration: r.duration, alone: r.alone, before: before, pinned: r.pinned) else { return (nil, true) }
        if let early { return (p.name(early), false) }
        guard watched else { return (p.name(.gone), false) }
        waiting[r.stamp] = p
        if waiting.count > Self.waitingMost, let old = waiting.keys.min() { waiting.removeValue(forKey: old) }
        return (nil, false)
    }

    mutating func ended(_ stamp: Int, _ end: Typist.OwnLetter) -> String? {
        if let p = waiting.removeValue(forKey: stamp) { return p.name(end) }
        endedDown[stamp] = end
        if endedDown.count > Self.kept, let old = endedDown.keys.min() { endedDown.removeValue(forKey: old) }
        return nil
    }

    mutating func reset() {
        waiting = [:]
        endedDown = [:]
    }
}

final class HoldTimes {
    private var ms: [Double] = []
    private var pinned = 0
    let every: Int
    static let bounds: [Double] = [100, 150, 200, 250, 300, 400]
    static let names = ["lt100", "b100_150", "b150_200", "b200_250", "b250_300", "b300_400", "ge400"]

    init(every: Int = 200) { self.every = every }

    func add(_ v: Double) {
        ms.append(v)
        if ms.count >= every { flush() }
    }

    func addPinned() { pinned += 1 }

    func fields() -> [(String, Double)]? {
        guard !ms.isEmpty else { return nil }
        let s = ms.sorted()
        let n = s.count
        var counts = [Double](repeating: 0, count: Self.names.count)
        for v in s { counts[Self.bounds.firstIndex(where: { v < $0 }) ?? Self.bounds.count] += 1 }
        var f: [(String, Double)] = [("n", Double(n)), ("p50_ms", s[n / 2]), ("p95_ms", s[min(n - 1, n * 95 / 100)]),
                                     ("p99_ms", s[min(n - 1, n * 99 / 100)]), ("max_ms", s[n - 1])]
        for (name, c) in zip(Self.names, counts) { f.append((name, c)) }
        f.append(("pinned", Double(pinned)))
        return f
    }

    func flush() {
        if let f = fields() { Log.event("home-hold-times", f) }
        ms = []
        pinned = 0
    }
}
