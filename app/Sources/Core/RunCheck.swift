// After a correction that deleted in Spotlight, the panel's text is read and the typist rebuilt from it if they differ.
import Foundation

struct FieldText: Equatable {
    var text: String
    var caret: Int
    var selection: Int
}

struct RunCheck {
    static let settle: TimeInterval = 0.02
    static let readTimeout: TimeInterval = 0.15
    static let patience: TimeInterval = 0.5
    static let between: TimeInterval = 0.004

    private(set) var due = false
    private(set) var anchor: Int?
    private(set) var run = -1
    private(set) var out: (id: Int, model: [Character], spoiled: Bool)?
    private var reads = 0
    private var since: TimeInterval?
    private var differed: (shown: [Character], model: [Character])?
    private var unplaced: String?
    private(set) var deletedUnplaced = false
    private var carried: Int?

    enum Step: Equatable {
        case same
        case differs([Character])
        case again
        case end(String)
        case stale
    }

    mutating func runStarted(clear: Bool, run: Int) {
        forget()
        anchor = clear ? 0 : carried
        carried = nil
        deletedUnplaced = false
        self.run = run
    }

    mutating func placeNow(run: Int) {
        guard run == self.run else { return }
        due = true
        since = nil
        differed = nil
        unplaced = nil
    }

    mutating func sent(deleting: Bool, swallowing: Bool, run: Int) {
        if run != self.run {
            forget()
            self.run = run
            anchor = nil
            deletedUnplaced = false
        }
        if deleting { out?.spoiled = true }
        if deleting && anchor == nil { deletedUnplaced = true }
        if deleting && swallowing {
            due = true
            since = nil
            differed = nil
            unplaced = nil
        }
    }

    mutating func runGone() {
        forget()
        run = -1
        carried = nil
    }

    mutating func runEmptied() {
        carried = run >= 0 ? anchor : nil
    }

    func isDue(run: Int) -> Bool { due && run == self.run }

    func wantsRead(run: Int) -> Bool { isDue(run: run) && out == nil }

    mutating func readStarted(model: [Character], now: TimeInterval) -> Int {
        reads += 1
        out = (reads, model, false)
        if since == nil { since = now }
        return reads
    }

    mutating func answered(_ r: FieldText?, read: Int, model: [Character], run: Int, now: TimeInterval) -> Step {
        guard let o = out, o.id == read else { return .stale }
        out = nil
        guard isDue(run: run) else { return .stale }
        guard !o.spoiled, model.starts(with: o.model) else { return again(now) }
        guard let r else {
            if unplaced == "resync-unreadable" { return done(.end("resync-unreadable")) }
            unplaced = "resync-unreadable"
            differed = nil
            return again(now)
        }
        let added = Array(model[o.model.count...])
        switch place(r, o.model) {
        case .same(let a):
            anchor = a
            return done(.same)
        case .differs(let shown, let a):
            if let d = differed, o.model.starts(with: d.model), d.shown + o.model[d.model.count...] == shown {
                anchor = a
                return done(.differs(shown + added))
            }
            differed = (shown, o.model)
            unplaced = nil
            return again(now)
        case .unplaced(let why):
            if unplaced == why { return done(.end(why)) }
            unplaced = why
            differed = nil
            return again(now)
        }
    }

    private mutating func again(_ now: TimeInterval) -> Step {
        if let s = since, now - s > Self.patience { return done(.end("resync-unsteady")) }
        return .again
    }

    private mutating func done(_ s: Step) -> Step {
        due = false
        since = nil
        differed = nil
        unplaced = nil
        return s
    }

    private mutating func forget() {
        due = false
        out = nil
        since = nil
        differed = nil
        unplaced = nil
    }

    private enum Placed: Equatable {
        case same(Int)
        case differs([Character], Int)
        case unplaced(String)
    }

    private func place(_ r: FieldText, _ model: [Character]) -> Placed {
        let u = r.text.utf16
        guard r.selection == 0, r.caret == u.count else { return .unplaced("resync-mismatch") }
        if let a = anchor {
            guard a <= r.caret, let i = u.index(u.startIndex, offsetBy: a, limitedBy: u.endIndex)?.samePosition(in: r.text)
            else { return .unplaced("resync-mismatch") }
            let shown = Array(r.text[i...])
            return shown == model ? .same(a) : .differs(shown, a)
        }
        if deletedUnplaced { return .unplaced("resync-no-anchor") }
        let all = Array(r.text)
        guard all.count >= model.count, Array(all.suffix(model.count)) == model else {
            return .unplaced("resync-no-anchor")
        }
        return .same(r.caret - String(model).utf16.count)
    }
}
