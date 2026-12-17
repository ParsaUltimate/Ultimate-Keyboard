// The typed changes on their way, so that a key pressed meanwhile never overtakes them.
public struct OwnEvents {
    public static let lostAfter: UInt64 = 500_000_000
    public private(set) var count = 0
    public private(set) var last: UInt64 = 0

    public init() {}

    public mutating func posted(at now: UInt64) {
        count += 1
        last = now
    }
    public mutating func seen(at now: UInt64) {
        if count > 0 { count -= 1 }
        last = now
    }
    public mutating func check(pressed: UInt64, now: UInt64) {
        if now > last && now - last > Self.lostAfter && !(pressed > 0 && pressed < last) { count = 0 }
    }
    public mutating func forget() { count = 0 }
}
