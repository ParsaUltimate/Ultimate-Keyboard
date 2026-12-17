// Whether the field in front is a browser's address bar, told from the field itself.
import Foundation

public enum AddressBar {
    public enum Telling { case byId, byPlace }
    public static let browsers: [String: Telling] = {
        var m: [String: Telling] = [
            "org.mozilla.firefox": .byId, "org.mozilla.firefoxdeveloperedition": .byId, "org.mozilla.nightly": .byId,
            "com.apple.Safari": .byPlace, "com.apple.SafariTechnologyPreview": .byPlace,
        ]
        for b in chromium { m[b] = .byPlace }
        return m
    }()
    public static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev",
        "com.microsoft.edgemac.Canary", "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly",
        "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]
    public static let id = "urlbar-input"
    public static let roles: Set<String> = ["AXTextField", "AXComboBox"]
    public static let groupRole = "AXGroup"
    public static func mayBe(_ role: String, _ telling: Telling) -> Bool {
        roles.contains(role) || telling == .byId && role == groupRole
    }
    public static let wait: TimeInterval = 0.15
    static let most: [Telling: Int] = [.byId: 24, .byPlace: 6]

    public enum Above { case role(String), none, noAnswer }

    public static func isBar(_ telling: Telling, role: String?, id: () -> String?, up: () -> Above) -> Bool? {
        guard let role else { return nil }
        guard mayBe(role, telling) else { return false }
        if telling == .byId {
            guard let i = id() else { return nil }
            if i != Self.id { return false }
        }
        for _ in 0..<(most[telling] ?? 0) {
            switch up() {
            case .noAnswer: return nil
            case .none: return telling == .byId ? true : nil
            case .role("AXWebArea"): return false
            case .role("AXToolbar") where telling == .byPlace: return true
            case .role("AXWindow"): return telling == .byId ? true : nil
            case .role: continue
            }
        }
        return nil
    }
}

public struct AheadOnce {
    private var told = false
    public init() {}
    public mutating func left() { told = false }
    public mutating func due(composing: Bool) -> Bool {
        guard !told else { return false }
        told = true
        return !composing
    }
}

protocol MarkBar {
    func select(_ r: Range<Int>) -> Bool
    func selected() -> Range<Int>?
    func replaceSelected(with text: String) -> Bool
}

public struct BarFocus {
    public enum Place: String { case bar, elsewhere, unknown }
    public enum Came: Equatable {
        case nothing
        case entered
        case readAgain
    }

    public private(set) var place = Place.unknown
    private var placeAt: TimeInterval = -1000
    public private(set) var typed = false
    private var allSelected = false

    private var outside: Int?
    private var clicks: [(at: TimeInterval, seen: Bool)] = []
    private var downAt: (x: Double, y: Double)?
    private var last: (at: TimeInterval, x: Double, y: Double)?
    private var dragged = false
    private var agains = 0
    private var focusAt: TimeInterval = -1000
    private var movedAt: TimeInterval = -1000
    private var knownElsewhere: Bool { place == .elsewhere && placeAt >= focusAt + Self.quiet }
    private var pid: Int32 = 0
    private var away: [Int32: Int] = [:]
    private var leaving: Int?

    public private(set) var marked = false
    private var returned = false
    private var markSeen: (at: Int, count: Int, began: TimeInterval)?

    static let settles = 0.3
    static let forgets = 1.0
    static let still = 4.0
    static let quiet = 0.15
    public static let afterClick = 0.04
    public static let again = 0.12
    public static let afterClickAgain = [0.35, 0.7]
    public static let afterKey = 0.05
    public static let markStays = 0.15

    public init() {}

    public mutating func front(_ p: Int32, now: TimeInterval) {
        guard p != pid else { return }
        let byClick = last.map { now - $0.at < Self.settles } ?? false
        away[pid] = byClick ? leaving : knownElsewhere ? outside : nil
        leaving = nil
        if away.count > 16 { away.removeAll() }
        pid = p
        place = .unknown
        placeAt = -1000
        outside = away[p]
        clicks = clicks.filter { now - $0.at < Self.forgets }.map { ($0.at, false) }
        typed = false
        allSelected = false
        agains = 0
        markSeen = nil
    }

    public mutating func mouseDown(x: Double, y: Double, now: TimeInterval) {
        if !knownElsewhere && placeAt > -1000 { outside = nil }
        leaving = knownElsewhere ? outside : nil
        clicks.removeAll { $0.seen && now - $0.at > Self.settles }
        clicks.append((now, false))
        if clicks.count > 4 { clicks.removeFirst() }
        downAt = (x, y)
        last = (now, x, y)
        focusAt = now
        movedAt = now
        dragged = false
        typed = false
        allSelected = false
        agains = 0
        markSeen = nil
    }

    public func clicked(now: TimeInterval) -> (x: Double, y: Double)? {
        last.flatMap { now - $0.at < Self.forgets ? ($0.x, $0.y) : nil }
    }

    @discardableResult public mutating func mouseUp(x: Double, y: Double, now: TimeInterval) -> Bool {
        guard let d = downAt else { return false }
        downAt = nil
        focusAt = now
        movedAt = now
        agains = 0
        if abs(d.x - x) > Self.still || abs(d.y - y) > Self.still { dragged = true }
        return dragged
    }

    mutating func key(_ k: KeyInput, now: TimeInterval) -> Bool {
        typed = true
        allSelected = false
        leaving = nil
        markSeen = nil
        returned = k.keyCode == Keys.returnKey || k.keyCode == Keys.keypadEnter
        if returned && !knownElsewhere { marked = false }
        if SuggestingField.deleteKeys.contains(k.keyCode) { return false }
        let caret = Self.caretKeys.contains(k.keyCode)
        let shortcut = k.modifiers.intersection([.command, .control])
        if shortcut.isEmpty && k.character != nil { return false }
        movedAt = now
        agains = 0
        if !shortcut.isEmpty {
            if k.keyCode == Self.tab && shortcut.contains(.command) { return false }
            focusAt = now
            outside = nil
            return !(shortcut == .command && k.character.map { Self.edits.contains($0) } ?? false)
        }
        if !caret { focusAt = now }
        if !caret || place != .elsewhere || clicks.contains(where: { !$0.seen || now - $0.at < Self.forgets }) { outside = nil }
        return !caret && k.keyCode != Keys.escape
    }
    private static let tab: UInt16 = 48
    private static let caretKeys: Set<UInt16> = [115, 116, 119, 121, 123, 124, 125, 126]
    private static let edits: Set<Character> = ["a", "c", "v", "x", "z", "Z"]

    mutating func markSent() {
        markSeen = nil
        if !returned { marked = true }
    }

    public struct Reading {
        public var place: Place
        public var otherField = false
        public var after: Int?
        public var empty = false
        public var mark: Int?
        public var count = 0
        public var selected: Range<Int>?
        public var window: Int?
        public var began: TimeInterval

        public init(_ place: Place, otherField: Bool = false, after: Int? = nil, empty: Bool = false, window: Int? = nil,
                    began: TimeInterval) {
            self.place = place
            self.otherField = otherField
            self.after = after
            self.empty = empty
            self.window = window
            self.began = began
        }
    }

    mutating func take(_ r: Reading, field: inout SuggestingField, app: String?, newField: Bool, buttonDown: Bool,
                       lastKeyAt: TimeInterval) -> Came {
        if r.place != .bar || r.mark == nil { markSeen = nil }
        if r.began < focusAt { return .nothing }
        let settled = r.began >= focusAt + Self.quiet, still = r.began >= movedAt + Self.quiet
        place = r.place
        placeAt = r.began
        var came = Came.nothing
        switch r.place {
        case .unknown: break
        case .elsewhere:
            outside = r.window
            for i in clicks.indices where clicks[i].at < r.began { clicks[i].seen = true }
            field.elsewhere(field: newField || r.otherField && settled)
            if !settled { came = again() }
        case .bar:
            if buttonDown { return .nothing }
            let own = clicks.filter { !($0.seen && r.began - $0.at > Self.forgets) }
            let byClick = outside != nil && outside == r.window && own.count == 1 && !dragged
            let after = !still ? nil : r.empty ? 0 : lastKeyAt < r.began - Self.quiet ? r.after : nil
            if let after, after > 0 {
                outside = nil
                if field.byFocus { field.reset() }
            } else if after == 0 || byClick {
                outside = nil
                came = .entered
                allSelected = after == nil && !typed
            } else if !still && r.after != nil && !field.on {
                came = again()
            } else {
                outside = nil
            }
        }
        if came == .entered { field.entered(app: app, typed: typed) }
        return came
    }

    enum MarkBack: Equatable {
        case lookAgain
        case backspace
        case replace(at: Int, was: Range<Int>)
    }

    mutating func markBack(_ r: Reading, composing: Bool, lastKeyAt: TimeInterval, ownInFlight: Int,
                           buttonDown: Bool) -> MarkBack? {
        guard marked, r.place == .bar, let m = r.mark, !composing, lastKeyAt < r.began, focusAt <= r.began, ownInFlight == 0,
              !buttonDown else { return nil }
        if markSeen.map({ $0.at != m || $0.count != r.count }) ?? true { markSeen = (m, r.count, r.began) }
        guard let seen = markSeen, r.began - seen.began >= Self.markStays else { return .lookAgain }
        let behind = (m + 1)..<(m + 1)
        if r.selected == behind { return .backspace }
        if let s = r.selected { return .replace(at: m, was: s) }
        if allSelected { return .replace(at: m, was: 0..<r.count) }
        return clicks.isEmpty || typed ? .replace(at: m, was: behind) : nil
    }

    static func takeMark(_ bar: MarkBar, at m: Int, was: Range<Int>, until deadline: TimeInterval, now: () -> TimeInterval,
                         pause: (TimeInterval) -> Void) -> Bool {
        guard bar.select(m..<(m + 1)) else {
            _ = bar.select(was)
            return false
        }
        while bar.selected() != m..<(m + 1) {
            guard now() < deadline else {
                _ = bar.select(was)
                return false
            }
            pause(0.004)
        }
        let done = bar.replaceSelected(with: "")
        let without = { (i: Int) in i > m ? i - 1 : i }
        _ = bar.select(done ? without(was.lowerBound)..<without(was.upperBound) : was)
        return done
    }

    private mutating func again() -> Came {
        guard agains < 3 else { return .nothing }
        agains += 1
        return .readAgain
    }
}
