// When the text above the field is read again by itself, within a time budget and off the key path.
import Foundation

public struct AbovePace {
    public static let soon: [TimeInterval] = [0.5, 1, 2]
    public static let emptyFor: TimeInterval = 60
    public static let fresh: TimeInterval = 0.2

    public struct Place {
        public var electron = false, browser = false, guarded = false
        public var text: Bool?
        public var role: String?
        public var held: (since: TimeInterval, typed: Bool)?
        public init(electron: Bool = false, browser: Bool = false, guarded: Bool = false, text: Bool? = nil, role: String? = nil,
                    held: (since: TimeInterval, typed: Bool)? = nil) {
            (self.electron, self.browser, self.guarded, self.text, self.role, self.held)
                = (electron, browser, guarded, text, role, held)
        }
    }
    public enum Why { case soon, idle }

    public private(set) var found = false
    public private(set) var inPage = false
    private var readAt: TimeInterval = -1000
    private var idleAt: TimeInterval = -1000

    public init() {}

    public mutating func left() { (found, inPage) = (false, false) }

    public mutating func read(inPage p: Bool, timedOut: Bool = false, began: TimeInterval) {
        inPage = p || timedOut && inPage
        readAt = max(readAt, began)
    }

    public mutating func sent(found f: Bool) { found = f }

    public mutating func due(_ p: Place, now: TimeInterval, sinceKey: TimeInterval, sinceInput: () -> TimeInterval) -> Why? {
        let empty = p.held.map { inPage && now - $0.since <= Self.emptyFor } ?? false
        let field = AboveText.idleField(electron: p.electron, guarded: p.guarded, text: p.text, role: p.role,
                                        foundAbove: found || empty)
        guard field == true else { return nil }
        var why: Why?
        if p.browser, inPage, let h = p.held, !h.typed, let t = Self.soon.last(where: { h.since + $0 <= now }), readAt < h.since + t {
            why = .soon
        } else if ElectronFocus.rereadDue(text: true, sinceRead: now - idleAt, sinceKey: sinceKey, sinceInput: sinceInput) {
            why = .idle
        }
        if why != nil { (readAt, idleAt) = (now, now) }
        return why
    }

    public mutating func dueAtStart(_ p: Place, kind: String?, now: TimeInterval) -> Bool {
        guard kind != "address", kind != "launcher", p.held != nil, now - readAt >= Self.fresh,
              AboveText.idleField(electron: p.electron, guarded: p.guarded, text: p.text, role: p.role,
                                  foundAbove: found || inPage) == true else { return false }
        readAt = now
        return true
    }
}
