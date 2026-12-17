// Whether a word may still change once the space after it is on screen, in fields that hold only the current word.
import Foundation

public enum SpaceRule: Equatable {
    case open
    case wait
    case fixed
}

public enum WordsLook: String, Equatable, CaseIterable {
    case keeps
    case word
    case cleared
    case cut
    case wordOnly = "word-only"
    case wordAlone = "word-alone"
    case nothing
    case long
    case elements
    case dropped
    case unclear
    case unread
}

public enum FieldWords {
    public static let browsers: Set<String> = ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
                                               "org.mozilla.nightly", "com.google.Chrome", "com.apple.Safari",
                                               "com.apple.SafariTechnologyPreview"]

    public static let roles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]

    public static let settle: TimeInterval = 0.05
    public static let again: TimeInterval = 0.1
    public static let agains = 3
    public static let askWait: TimeInterval = 0.1

    public struct Expectation: Equatable {
        public var run: [Character]
        public var tail: [Character]
        public var current: [Character]
        public var spaced: Bool
        public var reads: Int
        public var word: Int
        public var lead: Bool = false
    }

    public static let boxMost = 48

    public static let boxLongest = 256

    public static func expectation(_ screen: [Character]) -> Expectation? {
        guard let first = screen.firstIndex(where: { $0 != " " }), first == 0 else { return nil }
        guard let last = screen.lastIndex(of: " ") else {
            return Expectation(run: screen, tail: screen, current: screen, spaced: false,
                               reads: String(screen).utf16.count + boxMost, word: 0)
        }
        var s = last
        while s > 0 && screen[s - 1] == " " { s -= 1 }
        var w = s
        while w > 0 && screen[w - 1] != " " { w -= 1 }
        let tail = Array(screen[w...])
        var word = 0
        for i in 0...last where screen[i] == " " && (i == 0 || screen[i - 1] != " ") { word += 1 }
        return Expectation(run: screen, tail: tail, current: Array(screen[(last + 1)...]), spaced: true,
                           reads: String(tail).utf16.count + 1, word: word, lead: w > 0)
    }

    public static func judge(before: String, whole: Bool, _ e: Expectation) -> WordsLook {
        let b = before.map { $0 == "\u{00A0}" ? " " : $0 }
        if b.contains("\u{FFFC}") { return .elements }
        guard e.spaced else {
            if b.isEmpty { return .nothing }
            guard b.count >= e.tail.count && b.suffix(e.tail.count).elementsEqual(e.tail) else { return .unclear }
            if whole && b.first == " " && !b.dropFirst().contains(" ") { return .dropped }
            let pre = b.dropLast(e.tail.count)
            guard let space = pre.lastIndex(of: " ") else { return .word }
            return pre[..<space].contains(where: { $0 != " " }) || !whole ? .keeps : .word
        }
        if b.count >= e.tail.count && b.suffix(e.tail.count).elementsEqual(e.tail) {
            guard e.lead else { return .keeps }
            if b.count > e.tail.count { return b[b.count - e.tail.count - 1] == " " ? .keeps : .unclear }
            return whole ? .cut : .unclear
        }
        guard whole else { return .unclear }
        if e.current.isEmpty {
            if b.isEmpty { return .cleared }
            return b.allSatisfy { $0 == " " } ? .dropped : .unclear
        }
        if b.isEmpty { return .nothing }
        if b.first == " " && b.dropFirst().elementsEqual(e.current) { return .wordOnly }
        if b.elementsEqual(e.current) { return .wordAlone }
        return .unclear
    }

    static func fold(_ c: Character) -> Character {
        switch c {
        case "\u{00A0}": return " "
        case "\u{2018}", "\u{2019}", "\u{02BC}", "\u{0060}", "\u{00B4}": return "'"
        case "\u{201C}", "\u{201D}", "\u{201E}": return "\""
        case "\u{2013}", "\u{2014}", "\u{2212}": return "-"
        default: return Character(String(c).lowercased())
        }
    }

    public static func holds(before: String, whole: Bool, _ run: [Character]) -> Bool? {
        let b = Array(before)
        let n = min(b.count, run.count)
        guard zip(b.suffix(n), run.suffix(n)).allSatisfy({ fold($0) == fold($1) }) else { return nil }
        if b.count >= run.count { return true }
        return whole ? false : nil
    }

    public static func look(_ n: AboveNode, _ es: [Expectation], wait: TimeInterval = askWait)
        -> (look: WordsLook, timedOut: Bool, word: Int, at: Int, held: Bool) {
        var timedOut = false
        guard let newest = es.first else { return (.unread, false, 0, -1, false) }
        guard let c = n.caret(wait: wait, timedOut: &timedOut) else { return (.unread, timedOut, newest.word, -1, false) }
        let most = es.map(\.reads).max()!
        if c.count > max(most, boxLongest) { return (.long, timedOut, newest.word, 0, false) }
        let runs = es.map { min(String($0.run).utf16.count, boxLongest) + 1 }
        var units: [UInt16] = []
        var from = c.location
        if c.location > 0 {
            from = max(0, c.location - max(most, runs.max()!))
            guard let s = n.string(NSRange(location: from, length: c.location - from), wait: wait, timedOut: &timedOut)
            else { return (.unread, timedOut, newest.word, -1, false) }
            units = Array(s.utf16)
        }
        func piece(_ start: Int) -> String { String(decoding: units[min(units.count, start - from)...], as: UTF16.self) }
        for (i, e) in es.enumerated() {
            let start = max(from, c.location - e.reads)
            let l = judge(before: piece(start), whole: start == 0, e)
            if l == .unclear || c.length > 0 && l != .keeps && l != .word { continue }
            guard l == .keeps else { return (l, timedOut, e.word, i, false) }
            let all = max(from, c.location - runs[i])
            switch holds(before: piece(all), whole: all == 0, e.run) {
            case true?: return (.keeps, timedOut, e.word, i, true)
            case false?: return (.cut, timedOut, e.word, i, false)
            case nil: return (.keeps, timedOut, e.word, i, false)
            }
        }
        return (.unclear, timedOut, newest.word, -1, false)
    }
}

public final class WordsCheck {
    public enum Verdict: String, Equatable {
        case unknown, keeps, long, elements, wordOnly = "word-only", drops, helper, passesOn = "passes-on",
             gaveUp = "gave-up"
    }
    public private(set) var verdict: Verdict = .unknown
    public private(set) var checked = false
    public private(set) var unclear = 0
    public static let maxUnclear = 6
    private var onlyAt: Int?
    private var nothings = 0
    private var echoedAt: Int?
    private var spaceKeptAt: Int?
    private var confirmed: Int?

    public init() {}

    public func rule(changes: Int) -> SpaceRule {
        guard checked, verdict == .keeps else { return rule }
        return confirmed == changes ? .open : .wait
    }

    public var rule: SpaceRule {
        guard checked else { return .open }
        switch verdict {
        case .unknown: return .wait
        case .wordOnly, .drops: return .fixed
        case .keeps, .long, .elements, .helper, .passesOn, .gaveUp: return .open
        }
    }

    public var watching: Bool { checked && (verdict == .keeps || verdict == .drops) }

    public var wantsLook: Bool { checked && (verdict == .unknown || watching) }

    public func holdsTail(_ l: WordsLook) -> Bool { checked && verdict == .drops && (l == .keeps || l == .cut) }

    public var looksForPause: Bool { wantsLook && verdict != .drops }

    public static func letsPause(_ l: WordsLook, at: Int) -> Bool {
        switch l {
        case .keeps, .word: return at == 0
        case .long, .elements: return true
        case .cleared, .cut, .wordOnly, .wordAlone, .nothing, .dropped, .unclear, .unread: return false
        }
    }

    @discardableResult
    public func reset(checked c: Bool) -> Bool {
        let was = rule
        checked = c
        verdict = .unknown
        unclear = 0
        onlyAt = nil
        nothings = 0
        echoedAt = nil
        spaceKeptAt = nil
        confirmed = nil
        return rule != was
    }

    @discardableResult
    public func observe(_ l: WordsLook, word: Int = 0, changes: Int? = nil) -> Bool {
        guard wantsLook else { return false }
        if watching {
            guard verdict == .keeps else { return false }
            switch l {
            case .keeps:
                if let changes { confirmed = changes }
                return false
            case .cleared, .cut, .wordAlone, .wordOnly:
                verdict = .drops
                return true
            case .long:
                verdict = .long
                return true
            case .elements:
                verdict = .elements
                return true
            case .unclear, .nothing, .dropped:
                confirmed = nil
                return false
            case .word, .unread:
                return false
            }
        }
        switch l {
        case .keeps:
            verdict = .keeps
            confirmed = changes
        case .long: verdict = .long
        case .elements: verdict = .elements
        case .word:
            echoedAt = word
            return false
        case .wordOnly:
            echoedAt = word
            guard let at = onlyAt, at != word else {
                onlyAt = word
                return false
            }
            verdict = .wordOnly
        case .wordAlone:
            echoedAt = word
            guard spaceKeptAt == word else { return false }
            verdict = .helper
        case .cleared:
            guard let at = echoedAt, at == word - 1 else { return false }
            verdict = .drops
        case .cut: verdict = .drops
        case .nothing:
            guard echoedAt == nil else { return false }
            nothings += 1
            guard nothings >= 2 else { return false }
            verdict = .passesOn
        case .dropped:
            if word > 0 { spaceKeptAt = word }
            return false
        case .unclear, .unread:
            unclear += 1
            guard unclear >= Self.maxUnclear else { return false }
            verdict = .gaveUp
        }
        return true
    }
}
