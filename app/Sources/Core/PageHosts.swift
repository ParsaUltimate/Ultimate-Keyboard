// The hosts of opened pages (none in Naimer Keyboard: the watcher that would note them never starts).
import Foundation

public enum PageHost {
    public static func of(_ address: String) -> String? {
        let s = Array(address.utf8.prefix(4096))
        guard let colon = s.firstIndex(of: UInt8(ascii: ":")), colon + 2 < s.count,
              s[colon + 1] == UInt8(ascii: "/"), s[colon + 2] == UInt8(ascii: "/"),
              ["http", "https"].contains(String(decoding: s[..<colon], as: UTF8.self).lowercased()) else { return nil }
        var part = s[(colon + 3)...].prefix { !"/?#\\".utf8.contains($0) }
        if let at = part.lastIndex(of: UInt8(ascii: "@")) { part = part[(at + 1)...] }
        return plain(String(decoding: part, as: UTF8.self))
    }

    static func plain(_ text: String) -> String? {
        let p = text.lowercased().split(separator: ":", omittingEmptySubsequences: false)
        guard let host = p.first, p.count <= 2, (1...253).contains(host.utf8.count),
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
              host.utf8.first != 46, host.utf8.last != 46, !host.contains("..") else { return nil }
        guard p.count == 2 else { return String(host) }
        guard (1...5).contains(p[1].utf8.count), p[1].utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return "\(host):\(p[1])"
    }

    static func word(_ typed: [Character]) -> String {
        let words = typed.split(separator: " ")
        return words.count == 1 ? String(words[0]) : ""
    }

    static func typed(_ word: String, opened host: String, whole only: Bool = false) -> String? {
        var w = Substring(word.lowercased())
        for scheme in ["https://", "http://"] where w.hasPrefix(scheme) { w = w.dropFirst(scheme.count) }
        let name = w.prefix { !"/?#".contains($0) }
        guard !name.isEmpty else { return nil }
        let short = bare(Substring(host)), mine = bare(name), whole = name.count < w.count
        if mine == short || !whole && !only && (short.hasPrefix(mine) || host.hasPrefix(name)) { return host }
        let noPort = short.prefix { $0 != ":" }
        if mine == noPort { return host }
        guard let h = plain(String(mine)), h.contains("."), !h.contains(":"), noPort.hasSuffix("." + h) else { return nil }
        return h
    }

    static func bare(_ host: Substring) -> Substring { host.hasPrefix("www.") ? host.dropFirst(4) : host }
}

public struct PageHosts {
    public static let most = 2000
    public static let mostBytes = 48_000

    public struct Count: Equatable {
        public var typed = 0, seen = 0
    }

    private var all: [String: (count: Count, last: Int)] = [:]
    private var step = 0
    public var version: Int { step }
    public var count: Int { all.count }
    public init() {}
    public subscript(_ host: String) -> Count? { all[host]?.count }

    public mutating func opened(_ host: String, typed: String? = nil) {
        step += 1
        if let typed { add(typed) { $0.typed += 1 } }
        if typed != host { add(host) { $0.seen += 1 } }
    }

    private mutating func add(_ host: String, _ change: (inout Count) -> Void) {
        var e = all[host] ?? (Count(), 0)
        change(&e.count)
        e.last = step
        all[host] = e
        if all.count > Self.most, let old = all.min(by: { $0.value.last < $1.value.last })?.key { all[old] = nil }
    }

    func sent(bytes: Int = mostBytes) -> [String: [String: Int]] {
        let order = all.sorted {
            let (a, b) = ($0.value, $1.value)
            return a.count.typed != b.count.typed ? a.count.typed > b.count.typed
                : a.last != b.last ? a.last > b.last : $0.key < $1.key
        }
        var out: [String: [String: Int]] = [:], left = bytes - 2
        for (host, e) in order {
            var c: [String: Int] = [:]
            if e.count.typed > 0 { c["typed"] = e.count.typed }
            if e.count.seen > 0 { c["seen"] = e.count.seen }
            left -= host.utf8.count + 5 + c.reduce(0) { $0 + $1.key.utf8.count + 4 + String($1.value).utf8.count }
            guard left >= 0 else { break }
            out[host] = c
        }
        return out
    }
}

struct OpenedPages<Page> {
    enum Reading: Equatable { case opened(String, typed: String?), same, other }

    let same: (Page, Page) -> Bool
    private var known: [(page: Page, host: String)] = []
    private var returns: [(text: String, window: Page, at: TimeInterval, passed: Bool)] = []
    private var places: [(window: Page, host: String?, since: TimeInterval)] = []
    private var came: [(window: Page, yes: Bool)] = []
    static var kept: Int { 64 }
    static var returnsKept: Int { 16 }
    static var windowsKept: Int { 16 }
    static var opens: ClosedRange<TimeInterval> { 0.1...20 }

    init(same: @escaping (Page, Page) -> Bool) { self.same = same }

    @discardableResult
    mutating func returned(_ text: String?, window: Page?, now: TimeInterval) -> Bool {
        guard let text, !text.isEmpty, let window else { return false }
        returns.append((text, window, now, false))
        if returns.count > Self.returnsKept { returns.removeFirst() }
        let before = came.firstIndex { same($0.window, window) }
        let none = before.map { !came[$0].yes } ?? false
        if let before { came.remove(at: before) }
        came.append((window, false))
        if came.count > Self.windowsKept { came.removeFirst() }
        return none
    }

    mutating func forget(_ window: Page) {
        returns.removeAll { same($0.window, window) }
        came.removeAll { same($0.window, window) }
    }

    private mutating func noteCame(_ r: Reading?, in window: Page) -> Reading? {
        if let r, r != .same, let i = came.firstIndex(where: { same($0.window, window) }) { came[i].yes = true }
        return r
    }

    func awaited(in window: Page, now: TimeInterval) -> Bool {
        returns.last { same($0.window, window) }.map { !$0.passed && now - $0.at < Self.opens.upperBound } ?? false
    }

    mutating func read(_ page: Page, window: Page, host: String, loaded: TimeInterval? = nil, now: TimeInterval) -> Reading {
        let r = reading(page, window: window, host: host, loaded: loaded, now: now)
        _ = noteCame(r, in: window)
        return r
    }

    private mutating func reading(_ page: Page, window: Page, host: String, loaded: TimeInterval?, now: TimeInterval) -> Reading {
        if let seen = again(page, host) { return seen }
        remember(page, host)
        guard let i = naming(host, in: window, { at, _ in (loaded ?? at) >= at && now - at > Self.opens.lowerBound }) else {
            passed(in: window, now) { (loaded ?? $0) >= $0 }
            return .opened(host, typed: nil)
        }
        return .opened(host, typed: PageHost.typed(returns.remove(at: i).text, opened: host))
    }

    mutating func stands(_ window: Page, at host: String?, sure: Bool = true, now: TimeInterval) -> Reading? {
        noteCame(standing(window, at: host, sure: sure, now: now), in: window)
    }

    private mutating func standing(_ window: Page, at host: String?, sure: Bool, now: TimeInterval) -> Reading? {
        guard host != nil || sure else { return nil }
        var since = now
        if let i = places.firstIndex(where: { same($0.window, window) }) {
            let old = places.remove(at: i)
            if old.host == host { since = old.since }
        }
        places.append((window, host, since))
        if places.count > Self.windowsKept { places.removeFirst() }
        guard let host else { return nil }
        let i = naming(host, in: window) { at, whole in now - at > Self.opens.lowerBound && (whole || since > at) }
        let seen = again(window, host)
        if seen == nil { remember(window, host) }
        if let i { return .opened(host, typed: PageHost.typed(returns.remove(at: i).text, opened: host)) }
        passed(in: window, now) { since > $0 }
        return seen ?? .opened(host, typed: nil)
    }

    private func naming(_ host: String, in window: Page, _ may: (_ at: TimeInterval, _ whole: Bool) -> Bool) -> Int? {
        func last(whole: Bool) -> Int? {
            returns.lastIndex { same($0.window, window) && (whole || !$0.passed) && may($0.at, whole) && PageHost.typed($0.text, opened: host, whole: whole) != nil }
        }
        return last(whole: true) ?? last(whole: false)
    }

    private mutating func passed(in window: Page, _ now: TimeInterval, _ may: (TimeInterval) -> Bool) {
        for i in returns.indices where same(returns[i].window, window) && may(returns[i].at) && now - returns[i].at > Self.opens.lowerBound { returns[i].passed = true }
    }

    private mutating func again(_ page: Page, _ host: String) -> Reading? {
        guard let i = known.firstIndex(where: { $0.host == host && same($0.page, page) }) else { return nil }
        let last = i == known.count - 1
        known.append(known.remove(at: i))
        return last ? .same : .other
    }

    private mutating func remember(_ page: Page, _ host: String) {
        known.append((page, host))
        if known.count > Self.kept { known.removeFirst() }
    }
}

final class KeyQuiet {
    private let lock = NSLock()
    private var last: TimeInterval = -1000
    private var types = false

    func key(at time: TimeInterval) { lock.lock(); last = time; lock.unlock() }
    func typing(_ on: Bool) { lock.lock(); types = on; lock.unlock() }
    var from: TimeInterval? { lock.lock(); defer { lock.unlock() }; return types ? nil : last + LookPace.quiet }
    func pressed(since time: TimeInterval) -> Bool { lock.lock(); defer { lock.unlock() }; return types || last > time }
}

struct LookPace {
    static let quiet: TimeInterval = 1
    static let after: TimeInterval = 0.25, longest: TimeInterval = 1
    static let first: TimeInterval = 0.03
    static let gaps: ClosedRange<TimeInterval> = 0.25...30, again: TimeInterval = 8
    static let titles = 8
    private var gap: TimeInterval = 0
    private var last: TimeInterval = -1000
    private var told = 0
    private(set) var due: TimeInterval?
    private var since: TimeInterval?
    private var putOff = false
    enum Why { case told, returned, again }
    private(set) var why = Why.told

    mutating func notice(title: Bool, now: TimeInterval) -> TimeInterval? {
        if due != nil && why == .returned { return nil }
        told = title ? told + 1 : 0
        if told <= Self.titles { gap = 0 }
        var at = max(now + Self.after, last + gap)
        if title, let d = due, d <= at { return nil }
        let first = since ?? now
        if !title { at = min(at, max(now, first + Self.longest)) }
        (due, since, why) = (at, first, .told)
        return at
    }

    mutating func returned(now: TimeInterval) -> TimeInterval {
        why = due != nil || putOff ? .returned : .told
        let at = now + (why == .returned ? Self.first : Self.after)
        (gap, told, due, since, putOff) = (0, 0, at, now, false)
        return at
    }

    mutating func typingOver(now: TimeInterval) -> TimeInterval? {
        guard putOff else { return nil }
        putOff = false
        return notice(title: false, now: now)
    }

    enum Begins: Equatable { case now, at(TimeInterval), typingOver }
    mutating func begins(now: TimeInterval, from: TimeInterval?) -> Begins {
        guard let from else {
            (due, since, putOff) = (nil, nil, true)
            return .typingOver
        }
        guard now < from, why != .returned else {
            (due, since) = (nil, nil)
            return .now
        }
        due = from
        return .at(from)
    }

    mutating func stopped(from: TimeInterval?) -> TimeInterval? {
        guard let from else { putOff = true; return nil }
        (due, why) = (from, .told)
        return from
    }

    enum Found { case new, other, same, none }
    mutating func looked(_ found: Found, awaited: Bool, now: TimeInterval) -> TimeInterval? {
        last = now
        let first = why == .returned
        if found == .new || found == .other { (gap, told) = (0, 0) } else { gap = min(max(gap * 2, Self.gaps.lowerBound), Self.gaps.upperBound) }
        guard found == .none || awaited || first, gap <= Self.again else { return nil }
        (due, since, why) = (now + max(gap, Self.gaps.lowerBound), nil, .again)
        return due
    }
}

final class PageLooks<Page> {
    enum Found {
        case page(Page, window: Page, host: String, loaded: TimeInterval?)
        case window(Page, host: String?, sure: Bool)
        case none, hidden(Page), stopped
    }
    var ask: () -> Found = { .none }
    var quiet: () -> TimeInterval? = { 0 }
    var wake: (TimeInterval) -> Void = { _ in }
    var opened: (_ host: String, _ typed: String?) -> Void = { _, _ in }
    var count: (String) -> Void = { _ in }
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private var pages: OpenedPages<Page>
    private var pace = LookPace()

    init(same: @escaping (Page, Page) -> Bool) { pages = OpenedPages(same: same) }

    func leave() { pace = LookPace() }

    func notice(title: Bool) { if let at = pace.notice(title: title, now: now()) { wake(at) } }
    func typingOver() { if let at = pace.typingOver(now: now()) { wake(at) } }

    func returned(_ word: String?, window: Page?, at time: TimeInterval) {
        if pages.returned(word, window: window, now: time) { count("site-return-no-page") }
        wake(pace.returned(now: now()))
    }

    func fire() { if begins() { found(ask()) } }

    func begins() -> Bool {
        switch pace.begins(now: now(), from: quiet()) {
        case .now: return true
        case let .at(t): wake(t)
        case .typingOver: break
        }
        return false
    }

    func found(_ f: Found) {
        let reading: OpenedPages<Page>.Reading?, at: Page?
        var sure = true
        switch f {
        case .stopped:
            if let t = pace.stopped(from: quiet()) { wake(t) }
            return
        case .none: (reading, at) = (nil, nil)
        case let .hidden(window):
            pages.forget(window)
            (reading, at) = (nil, nil)
        case let .page(page, window, host, loaded): (reading, at) = (pages.read(page, window: window, host: host, loaded: loaded, now: now()), window)
        case let .window(window, host, known): (reading, at, sure) = (pages.stands(window, at: host, sure: known, now: now()), window, known)
        }
        var what = LookPace.Found.none
        switch reading {
        case let .opened(host, typed):
            what = .new
            if pace.why == .returned { count("site-page-at-return") }
            if pace.why == .again { count("site-page-looked-again") }
            opened(host, typed)
        case .same: what = sure ? .same : .none
        case .other: what = sure ? .other : .none
        case nil:
            count("site-look-none")
        }
        if let t = pace.looked(what, awaited: !sure || at.map { pages.awaited(in: $0, now: now()) } ?? false, now: now()) { wake(t) }
    }
}

extension PageBrowser {
    static func failedChrome(_ title: String, host: String) -> Bool {
        let name = PageHost.bare(Substring(host))
        guard title.hasPrefix(name), let chrome = title.range(of: "Chrome", options: .backwards) else { return false }
        let rest = title[title.index(title.startIndex, offsetBy: name.count)..<chrome.lowerBound]
        let path = rest.prefix { !$0.isWhitespace }
        guard path.isEmpty || path.first == "/" || path.first == "?" || path.first == "#" else { return false }
        return rest.dropFirst(path.count).split(separator: " ").filter { $0.count == 1 && dashes.contains($0.first!) }.count > 1
    }
}
