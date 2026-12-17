// The reads of fields and pages that are out, so that a key that waited can say why.
import Foundation

public final class ReadsOut {
    public enum Kind: Int, CaseIterable {
        case above, page, words, focus, line
    }
    public static let shared = ReadsOut()
    private let lock = NSLock()
    private var out = [Int](repeating: 0, count: Kind.allCases.count)
    private var ended = [TimeInterval](repeating: -1, count: Kind.allCases.count)
    private let clock: () -> TimeInterval

    public init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.clock = clock }

    public func begin(_ k: Kind) { lock.lock(); out[k.rawValue] += 1; lock.unlock() }
    public func end(_ k: Kind) { lock.lock(); out[k.rawValue] -= 1; ended[k.rawValue] = clock(); lock.unlock() }

    public func during(since: TimeInterval) -> [Kind] {
        lock.lock()
        defer { lock.unlock() }
        return Kind.allCases.filter { out[$0.rawValue] > 0 || ended[$0.rawValue] >= since }
    }
}

public final class KeyWait {
    public static let long: TimeInterval = 0.02
    static let most: TimeInterval = 5
    let times: Log.Latency
    private let reads: ReadsOut

    public init(reads: ReadsOut = .shared, every: Int = 200) {
        self.reads = reads
        times = Log.Latency(every: every, event: "key-wait")
    }

    public func took(pressed: TimeInterval, at now: TimeInterval) -> [String] {
        let wait = max(0, now - pressed)
        guard wait < Self.most else { return [] }
        let long = wait >= Self.long
        times.add(wait * 1000, late: long)
        return long ? ["key-waited"] + reads.during(since: pressed).map { "key-waited-\($0)-read-out" } : []
    }

    public func flush() { times.flush() }
}

public struct CountsPace {
    public private(set) var at = 100
    public init() {}
    public mutating func due(_ keys: Int) -> Bool {
        guard keys >= at else { return false }
        at = min(500, at * 2)
        return true
    }
}
