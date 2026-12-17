// Whether the field may show a suggestion after the caret (Spotlight, an address bar), which a Backspace only clears.
struct SuggestingField {
    static let browsers: [String: Set<Character>] = {
        var m: [String: Set<Character>] = [:]
        for (b, telling) in AddressBar.browsers {
            m[b] = telling == .byId ? ["l", "t", "n", "k", "P"] : ["l", "t", "n", "k", "N"]
        }
        return m
    }()
    static let deleteKeys: Set<UInt16> = [Keys.backspace, Keys.forwardDelete]
    static func mark(in browser: String?) -> Character {
        AddressBar.chromium.contains(browser ?? "") ? "\u{200A}" : "\u{200B}"
    }

    private(set) var on = false
    private(set) var spotlight = false
    private(set) var app: String?
    private(set) var byFocus = false
    var spotlightShortcut: (keyCode: UInt16, modifiers: Modifiers)? = (Keys.space, .command)

    static func spotlightShortcut(hotKey entry: Any?) -> (keyCode: UInt16, modifiers: Modifiers)? {
        guard let e = entry as? [String: Any] else { return (Keys.space, .command) }
        if let on = e["enabled"] as? Bool, !on { return nil }
        guard let v = e["value"] as? [String: Any], let p = v["parameters"] as? [Int], p.count == 3,
              (0..<128).contains(p[1]) else { return (Keys.space, .command) }
        var m: Modifiers = []
        if p[2] & (1 << 17) != 0 { m.insert(.shift) }
        if p[2] & (1 << 18) != 0 { m.insert(.control) }
        if p[2] & (1 << 19) != 0 { m.insert(.option) }
        if p[2] & (1 << 20) != 0 { m.insert(.command) }
        return (UInt16(p[1]), m)
    }
    private(set) var spotlightShown = false
    private(set) var panelComing = false
    private(set) var clear = false
    var inBar = false

    init() {}

    mutating func note(_ k: KeyInput, app front: String?) {
        if on && !spotlight && front != app { reset() }
        let held = k.modifiers.subtracting([.capsLock, .function])
        if let s = spotlightShortcut, k.keyCode == s.keyCode, held == s.modifiers {
            if on && spotlight {
                reset()
            } else {
                turnOn(spotlight: true, app: nil)
                panelComing = true
            }
            return
        }
        let shortcut = k.modifiers.intersection(.shortcut)
        if shortcut == .command, let front, let keys = Self.browsers[front], let c = k.character, keys.contains(c) {
            turnOn(spotlight: false, app: front)
            return
        }
        if Self.deleteKeys.contains(k.keyCode) { return }
        if !shortcut.isEmpty || k.character == nil { reset(); return }
        clear = false
    }

    mutating func setSpotlightShown(_ shown: Bool, whole: Bool = true) {
        if shown && whole { panelComing = false }
        guard shown != spotlightShown else { return }
        spotlightShown = shown
        if shown {
            if !(on && spotlight) { turnOn(spotlight: true, app: nil) }
        } else if spotlight {
            reset()
        }
    }

    func clears(deleteCount: Int) -> Bool { on && deleteCount > 0 }

    func first(deleteCount: Int) -> Delivery.First {
        guard deleteCount > 0 else { return .nothing }
        if on && spotlight { return spotlightShown ? .forwardDelete : inBar ? .mark : .nothing }
        return on || inBar ? .mark : .nothing
    }

    var inSpotlightPanel: Bool { on && spotlight && spotlightShown }

    var selects: Bool { on && (spotlight || app == "com.apple.Safari") }

    mutating func entered(app a: String?, typed: Bool) {
        guard !on, !spotlightShown, let a, Self.browsers[a] != nil else { return }
        turnOn(spotlight: false, app: a)
        byFocus = true
        if typed { clear = false }
    }

    mutating func elsewhere(field: Bool) {
        if on && !spotlight && (byFocus || field) { reset() }
    }

    mutating func cleared() { if on { clear = true } }

    mutating func reset() {
        on = false
        spotlight = false
        panelComing = false
        app = nil
        clear = false
        byFocus = false
    }

    private mutating func turnOn(spotlight s: Bool, app a: String?) {
        on = true
        spotlight = s
        app = a
        clear = true
        byFocus = false
    }
}
