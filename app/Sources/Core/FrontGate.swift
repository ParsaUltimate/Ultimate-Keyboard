// Where the keyboard takes keys at all, by the app and the element in front (never in lists, tables or apps that use plain keys).
import Foundation

final class FrontGate {
    struct Front: Equatable {
        var app: String?
        var pid: Int32
        var window: Int?
        var panel = false
        var under: [Int] = []
        var windowsTold: Int?
        var asked = false
        var ownWindow = true
        var stack: [Int] { window.map { [$0] + under } ?? [] }

        static func == (a: Front, b: Front) -> Bool {
            a.app == b.app && a.pid == b.pid && a.window == b.window && a.panel == b.panel
        }
    }

    static func same(_ run: Front, _ now: Front) -> Bool {
        if run == now { return true }
        guard run.app == now.app, run.pid == now.pid, run.panel == now.panel, let told = now.windowsTold ?? (now.asked ? 0 : nil),
              told == run.windowsTold ?? 0 else { return false }
        return common(run, now) != nil
    }

    static func common(_ a: Front, _ b: Front) -> Int? {
        let x = a.stack, y = b.stack
        guard let w = x.first(where: y.contains), w == y.first(where: x.contains) else { return nil }
        return w
    }

    static let guarded: Set<String> = ["org.mozilla.thunderbird", "org.mozilla.thunderbirdbeta",
                                       "org.mozilla.thunderbird-daily", "eu.betterbird.betterbird"]
    static let writingId = "msgcomposeWindow"
    static let retry: TimeInterval = 0.5
    static let childrenAsked = 4

    enum ChildId: Equatable { case id(String), without, late }

    static func documentId<Child>(of children: [Child], ask: (Child) -> ChildId) -> String? {
        for child in children.prefix(childrenAsked) {
            switch ask(child) {
            case .id(let id): return id
            case .without: continue
            case .late: return nil
            }
        }
        return ""
    }

    private let windowId: (Int32) -> String?
    private let askRole: ((Int32) -> Bool)?
    private let clock: () -> TimeInterval
    private var known: (pid: Int32, window: Int, writing: Bool, since: TimeInterval, last: TimeInterval)?
    private var failed: (pid: Int32, at: TimeInterval)?
    private var inEvent = false
    private var eventRead: (pid: Int32, window: Int?, writing: Bool?)?
    private var wakes: (pid: Int32, wake: GeckoWake)?
    private var windowUnread = false
    private(set) var reads = 0
    private(set) var runFront: Front?
    private var runAt: TimeInterval = 0
    private var runFieldKnown = false
    var onCount: ((String) -> Void)?

    struct Focus: Equatable {
        var pid: Int32
        var app: String? = nil
        var text: Bool?
        var role: String?
    }
    private(set) var focus: Focus?
    var focusOn = true
    var alwaysActive: Set<String> = []
    var electron: Set<String> = []
    var keepOnFocus = true
    var focusedApp: () -> Int32? = { nil }

    init(windowId: @escaping (Int32) -> String?, askRole: ((Int32) -> Bool)? = nil,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.windowId = windowId
        self.askRole = askRole
        self.clock = clock
    }

    static func isGuarded(_ app: String?) -> Bool { app.map { guarded.contains($0) } ?? false }

    func event<T>(_ body: () -> T) -> T {
        let outer = inEvent
        if !outer { (inEvent, eventRead) = (true, nil) }
        defer { if !outer { (inEvent, eventRead) = (false, nil) } }
        return body()
    }

    func allows(_ f: Front) -> Bool {
        windowUnread = false
        if f.panel { return true }
        if focusDormant(f) { return false }
        if !Self.isGuarded(f.app) { return true }
        guard f.pid > 0 else { return false }
        let ok: Bool?
        if let e = eventRead, e.pid == f.pid, e.window == f.window {
            ok = e.writing
        } else {
            ok = writes(f)
            if inEvent { eventRead = (f.pid, f.window, ok) }
        }
        windowUnread = ok == nil
        return ok ?? false
    }

    private func writes(_ f: Front) -> Bool? {
        let now = clock()
        if let x = failed, x.pid == f.pid, now - x.at < Self.retry { return kept(f) }
        failed = nil
        reads += 1
        onCount?("gate-window-id-read")
        guard let id = windowId(f.pid) else {
            onCount?("gate-window-id-unreadable")
            failed = (f.pid, now)
            return kept(f)
        }
        if id.isEmpty {
            onCount?("gate-window-id-none")
            known = nil
            wake(f.pid, now: now)
            return nil
        }
        let writing = id == Self.writingId
        if wakes?.pid == f.pid { wakes?.wake.read() }
        if let k = known, k.pid == f.pid, k.window == f.window, k.writing == writing {
            known?.last = now
        } else {
            known = f.window.map { (f.pid, $0, writing, now, now) }
        }
        return writing
    }

    private func kept(_ f: Front) -> Bool? {
        guard let k = known, k.pid == f.pid, k.window == f.window, k.last - k.since >= Self.retry else { return nil }
        onCount?(k.writing ? "gate-window-kept-writing" : "gate-window-kept-other")
        return k.writing
    }

    private func wake(_ pid: Int32, now: TimeInterval) {
        guard let askRole else { return }
        var w = wakes.flatMap { $0.pid == pid ? $0.wake : nil } ?? GeckoWake()
        guard w.due(silent: true, now: now) else { return }
        let answered = askRole(pid)
        w.asked(answered: answered, now: now)
        wakes = (pid, w)
        onCount?(answered ? "gate-role-asked" : "gate-role-ask-failed")
    }

    func takes(_ f: Front, _ typist: Typist) -> Bool {
        let ok = allows(f), unread = windowUnread
        if !f.panel {
            if let fo = focus, fo.pid == f.pid, let t = fo.text {
                onCount?(t ? "focus-text" : ok ? "focus-not-text-active" : "focus-dormant-role-\(fo.role ?? "none")")
            } else {
                onCount?("focus-unknown")
            }
            if let a = f.app, electron.contains(a) {
                let text = focus.flatMap { $0.pid == f.pid ? $0.text : nil }
                onCount?(ElectronFocus.keyCount(text: text, takes: ok))
            }
        }
        if ok { return true }
        if typist.isComposing {
            onCount?("run-ended-dormant")
            typist.endRun()
        }
        if unread { onCount?("dormant-key-window-unread") }
        onCount?("dormant-key")
        return false
    }

    func runStarted(_ f: Front) {
        runFront = f
        runAt = clock()
        runFieldKnown = focus.map { $0.pid == f.pid && $0.text == true } ?? false
    }

    func runMoved(_ now: Front) {
        if runFront != nil { runFront = now }
    }

    func runGoesOn(_ now: Front) -> Bool {
        guard let r = runFront else { return false }
        if Self.same(r, now) { return true }
        guard keepOnFocus, Self.otherWindowOnly(r, now) else { return false }
        guard let p = focusedApp() else {
            onCount?("front-focus-unknown")
            return false
        }
        guard p == r.pid else {
            onCount?("front-focus-elsewhere")
            return false
        }
        if now.ownWindow { runFront = now }
        return true
    }

    static func otherWindowOnly(_ run: Front, _ now: Front) -> Bool {
        run.app == now.app && run.pid == now.pid && !run.panel && !now.panel && !(run.ownWindow && now.ownWindow)
    }

    func windowTold(_ now: Front, focused: Int?) {
        guard let r = runFront, r.app == now.app, r.pid == now.pid, r.panel == now.panel,
              let f = focused ?? (r == now ? now.window : nil),
              let then = r.stack.firstIndex(of: f), let there = now.stack.firstIndex(of: f),
              r.stack[..<then].allSatisfy(now.stack[..<there].contains) else { return }
        runFront?.windowsTold = now.windowsTold
    }

    func heard(_ now: Front, focused: Int?, _ typist: Typist) {
        guard typist.isComposing, let r = runFront, r.app == now.app, r.pid == now.pid, r.panel == now.panel, r.windowsTold == nil,
              let f = focused, !r.stack.contains(f) else { return }
        onCount?("run-ended-window-heard")
        typist.endRun()
    }

    func focusUnknown(pid: Int32) { focus = Focus(pid: pid, text: nil, role: nil) }

    func focusRead(_ f: Focus, moved: Bool, newField: Bool, holds: Bool? = nil, began: TimeInterval? = nil,
                   _ typist: Typist) {
        focus = f
        guard moved && typist.isComposing else { return }
        let sleeps = focusOn && f.text == false && !(f.app.map { alwaysActive.contains($0) } ?? false)
        if !sleeps && newField {
            let before = began.map { $0 < runAt } ?? false
            if before || holds == true || holds == nil && !runFieldKnown {
                onCount?(before ? "run-kept-read-before" : holds == true ? "run-kept-holds-it" : "run-kept-first-field")
                runFieldKnown = true
                return
            }
        }
        if sleeps || newField {
            onCount?("run-ended-focus")
            typist.endRun()
        } else {
            onCount?("focus-moved-run-kept")
        }
    }

    func focusDormant(_ f: Front) -> Bool {
        guard focusOn, !f.panel, let fo = focus, fo.pid == f.pid, fo.text == false else { return false }
        if let a = f.app, alwaysActive.contains(a) { return false }
        return true
    }

    static func isText(role: String?, names: [String], valueSettable: Bool, gecko: Bool) -> Bool? {
        guard let role, role != "AXWindow", role != "AXApplication" else { return nil }
        if names.contains("AXSelectedTextRange") { return valueSettable ? true : nil }
        if maybeEditorOrSuggestion.contains(role) { return nil }
        if gecko { return geckoNotText.contains(role) ? false : nil }
        return false
    }
    static let maybeEditorOrSuggestion: Set<String> = ["AXWebArea", "AXStaticText", "AXMenuItem", "AXRow", "AXCell",
                                                       "AXGroup", "AXScrollArea", "AXLayoutArea", "AXUnknown",
                                                       "AXTextArea", "AXTextField", "AXComboBox"]
    static let geckoNotText: Set<String> = ["AXOutline", "AXTable", "AXList", "AXBrowser", "AXTabGroup", "AXButton",
                                            "AXLink", "AXCheckBox", "AXRadioButton", "AXImage", "AXSlider",
                                            "AXScrollArea", "AXToolbar", "AXPopUpButton", "AXMenuButton",
                                            "AXDisclosureTriangle", "AXSplitGroup"]

    func changeAllowed(_ now: Front) -> Bool {
        guard runGoesOn(now) else { return false }
        return allows(now)
    }
}

struct Hearing {
    private(set) var told: Int?
    private(set) var asked = true
    private var refusals = 0
    private var last: TimeInterval = 0

    mutating func refused(now: TimeInterval) -> TimeInterval? {
        refusals += 1
        last = now
        asked = refusals < GeckoWake.tries
        return asked ? GeckoWake.again : nil
    }

    func due(now: TimeInterval) -> Bool {
        told == nil && refusals > 0 && GeckoWake.askAgain(failed: refusals, since: now - last)
    }

    mutating func heard() { (told, asked) = (told ?? 0, false) }
    mutating func never() { (told, asked, refusals) = (nil, false, 0) }

    mutating func window() { told = told.map { $0 + 1 } }
    var late: Bool { refusals > 0 }
}

enum RunHeld {
    static let behind = 3
    static let longest = 4096

    static func look(_ n: AboveNode, _ run: [Character], wait: TimeInterval) -> (holds: Bool?, timedOut: Bool) {
        guard !run.isEmpty else { return (nil, false) }
        var timedOut = false
        if let c = n.caret(wait: wait, timedOut: &timedOut) {
            let units = min(c.location, String(run).utf16.count)
            if units == 0 { return (judge(before: "", run), timedOut) }
            guard let s = n.string(NSRange(location: c.location - units, length: units), wait: wait, timedOut: &timedOut)
            else { return (nil, timedOut) }
            return (judge(before: s, run), timedOut)
        }
        if timedOut { return (nil, true) }
        guard let all = n.whole(max: longest, wait: wait, timedOut: &timedOut) else { return (nil, timedOut) }
        return (judge(anywhere: all, run), timedOut)
    }

    static func judge(before: String, _ run: [Character]) -> Bool? {
        find(Array(before).map(FieldWords.fold), run) { text, part in text.count >= part.count && text.suffix(part.count).elementsEqual(part) }
    }

    static func judge(anywhere all: String, _ run: [Character]) -> Bool? {
        find(Array(all).map(FieldWords.fold), run) { text, part in
            text.count >= part.count && (0...(text.count - part.count)).contains { text[$0..<($0 + part.count)].elementsEqual(part) }
        }
    }

    private static func find(_ text: [Character], _ run: [Character], _ has: ([Character], ArraySlice<Character>) -> Bool) -> Bool? {
        let r = run.map(FieldWords.fold)
        for k in 0...min(behind, r.count - 1) where has(text, r.dropLast(k)) { return true }
        return r.count <= behind ? nil : false
    }
}
