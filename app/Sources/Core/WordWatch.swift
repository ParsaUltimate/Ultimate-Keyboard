// Counts only, for the log: words deleted while they looked right against words that were not; what showed and the
// keys are kept in memory until their line ends, never written.
import Foundation

final class WordWatch {
    static let mostSteps = 800

    private struct Step {
        var t: Double
        var kind: Typist.Note.Kind
        var how: String
        var keys: Int
        var ms: Double?
        var shown: String
        var typed: String
    }

    private var run: Int?
    private var steps: [Step] = []
    private var long = false
    private var counts: [String: Int] = [:]
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "homerow.word-watch", qos: .utility)

    func note(_ n: Typist.Note, typed: [Character], now: Double) {
        if let r = run, r != n.run { close() }
        run = n.run
        if steps.count < Self.mostSteps {
            steps.append(Step(t: now, kind: n.kind, how: n.how, keys: n.keys, ms: n.ms, shown: String(n.screen),
                              typed: String(typed)))
        } else {
            long = true
        }
        if n.kind == .end { close() }
    }

    private func close() {
        let s = steps, l = long
        steps = []
        long = false
        run = nil
        if l {
            add(["words-line-long": 1])
            return
        }
        guard s.count >= 2 else { return }
        queue.async { [weak self] in
            let line = s.map { WordPoints.Step(t: $0.t, kind: $0.kind, how: $0.how, keys: $0.keys, ms: $0.ms,
                                               shown: Array($0.shown), typed: Array($0.typed)) }
            var c: [String: Int] = [:]
            WordPoints.count(line, into: &c)
            self?.add(c)
        }
    }

    private func add(_ c: [String: Int]) {
        lock.lock()
        for (k, v) in c { counts[k, default: 0] += v }
        lock.unlock()
    }

    func take() -> [String: Int] {
        lock.lock()
        defer {
            counts = [:]
            lock.unlock()
        }
        return counts
    }

    func settle() { queue.sync {} }
}

enum WordPoints {
    struct Step {
        var t: Double
        var kind: Typist.Note.Kind
        var how: String
        var keys: Int
        var ms: Double?
        var shown: [Character]
        var typed: [Character]
    }

    struct Window {
        var changes = 0
        var back = false
        var late = false
        var earlier = false
        var pause = false
        var shape: String { changes == 0 ? "still" : back ? "back" : changes == 1 ? "once" : "more" }
    }

    struct Point {
        var group: String
        var window: Window?
        var dt: Double?
    }

    static func count(_ steps: [Step], into c: inout [String: Int]) {
        let (points, words) = points(steps)
        if words > 0 { c["words-all", default: 0] += words }
        for p in points {
            let g = "words-" + p.group
            c[g, default: 0] += 1
            guard let w = p.window, let dt = p.dt else { continue }
            c[g + "-" + w.shape, default: 0] += 1
            if w.late { c[g + "-late", default: 0] += 1 }
            if w.earlier { c[g + "-earlier", default: 0] += 1 }
            if w.pause { c[g + "-pause", default: 0] += 1 }
            c[g + "-dt-" + (dt < 0.2 ? "0" : dt < 0.5 ? "200" : dt < 1 ? "500" : "1000"), default: 0] += 1
        }
    }

    static func splitLast(_ s: [Character]) -> (before: ArraySlice<Character>, word: ArraySlice<Character>) {
        let i = s.lastIndex(where: { $0.isWhitespace }) ?? -1
        return (s[..<(i + 1)], s[(i + 1)...])
    }

    static func words<C: Collection>(_ s: C) -> [[Character]] where C.Element == Character {
        s.split(whereSeparator: { $0.isWhitespace }).map { Array($0) }
    }

    static func letters<C: Collection>(_ w: C) -> String where C.Element == Character {
        String(w).lowercased().filter { $0.isLetter }
    }

    static func target(_ s: [Character], _ idx: Int) -> (word: [Character], before: ArraySlice<Character>)? {
        guard idx >= 0 else { return nil }
        var k = -1, i = 0
        while i < s.count {
            if s[i].isWhitespace {
                i += 1
                continue
            }
            var j = i
            while j < s.count && !s[j].isWhitespace { j += 1 }
            k += 1
            if k == idx { return (Array(s[i..<j]), s[..<i]) }
            i = j
        }
        return nil
    }

    static func window(_ steps: [Step], _ a: Int, _ b: Int, idx: Int? = nil) -> Window {
        var ws: [[Character]] = [], early: [ArraySlice<Character>?] = []
        for i in (a - 1)...b {
            if i < 0 {
                ws.append([])
                early.append(nil)
            } else if let idx {
                if let x = target(steps[i].shown, idx) {
                    ws.append(x.word)
                    early.append(x.before)
                } else {
                    ws.append([])
                    early.append(nil)
                }
            } else {
                let x = splitLast(steps[i].shown)
                ws.append(Array(x.word))
                early.append(x.before)
            }
        }
        var w = Window()
        var first: Int?
        for t in 1..<ws.count where !ws[t].starts(with: ws[t - 1]) {
            w.changes += 1
            if first == nil { first = t }
        }
        if let first { w.back = ws[ws.count - 1].starts(with: ws[first - 1]) }
        w.late = (a...b).contains { steps[$0].kind == .key && (steps[$0].how == "typed" || (steps[$0].ms ?? 0) > 40) }
        w.earlier = (1..<early.count).contains { t in
            guard let e0 = early[t - 1] else { return false }
            guard let e1 = early[t] else { return true }
            return !e1.suffix(100).elementsEqual(e0.suffix(100))
        }
        w.pause = (a...b).contains { steps[$0].kind == .pause && steps[$0].how == "shown" }
        return w
    }

    static func points(_ steps: [Step]) -> (points: [Point], words: Int) {
        var out: [Point] = []
        let n = steps.count
        guard n >= 2 else { return (out, 0) }
        let final = words(steps[n - 1].shown)
        let k0 = steps[0].keys - (steps[0].kind == .key ? 1 : 0)
        var stack = [k0], tops: [Int] = [], belows: [Int?] = []
        var adds: [Int: [Int]] = [:], order: [Int] = [], delsIn = Set<Int>()
        var prev = k0
        for (i, s) in steps.enumerated() {
            let k = s.keys
            while stack.count > 1 && k < stack[stack.count - 1] { stack.removeLast() }
            if s.kind == .key && k == prev + 1 {
                if s.shown.last?.isWhitespace == true {
                    stack.append(k)
                } else {
                    let top = stack[stack.count - 1]
                    if adds[top] == nil { order.append(top) }
                    adds[top, default: []].append(i)
                }
            } else if s.kind == .key && k < prev {
                delsIn.insert(stack[stack.count - 1])
            }
            tops.append(stack[stack.count - 1])
            belows.append(stack.count >= 2 ? stack[stack.count - 2] : nil)
            prev = k
        }
        func place(_ i: Int) -> [Character]? {
            let idx = words(splitLast(steps[i].shown).before).count
            return idx < final.count ? final[idx] : nil
        }
        var i = 1
        while i < n {
            let s = steps[i]
            guard s.kind == .key && s.keys < steps[i - 1].keys else {
                i += 1
                continue
            }
            let j = i, top = tops[i - 1], kBefore = steps[i - 1].keys
            var lo = s.keys, e = i + 1
            while e < n && !(steps[e].kind == .key && steps[e].keys > steps[e - 1].keys) {
                lo = min(lo, steps[e].keys)
                e += 1
            }
            defer { i = e }
            let back = (1..<j).last(where: { x in steps[x].kind == .key && steps[x].keys < steps[x - 1].keys && tops[x] == top }) ?? -1
            let mine = (adds[top] ?? []).filter { x in back < x && x < j && steps[x].keys <= kBefore }
            let kw = kBefore - top
            var same: Bool?
            for x in e..<n {
                if steps[x].keys < lo { break }
                if steps[x].keys == kBefore {
                    let a = steps[x].typed, b = steps[j - 1].typed
                    same = a.count >= kBefore && b.count >= kBefore && a[lo..<kBefore].elementsEqual(b[lo..<kBefore])
                    break
                }
            }
            if kw == 0, let below = belows[i - 1], below <= lo, lo < top {
                let idx = words(splitLast(steps[j - 1].shown).before).count - 1
                guard let w0 = target(steps[j - 1].shown, idx)?.word, idx < final.count, !letters(w0).isEmpty else { continue }
                let two = (max(back + 1, 1)..<j).filter { x in steps[x].kind == .key && steps[x].keys == steps[x - 1].keys + 1 }
                guard two.count >= 2 else { continue }
                if letters(final[idx]) == letters(w0) && same == true { out.append(Point(group: "space")) }
                continue
            }
            if lo < top || kw <= 0 || mine.isEmpty { continue }
            let w0 = Array(splitLast(steps[j - 1].shown).word)
            guard let fw = place(j - 1), !letters(w0).isEmpty else { continue }
            guard letters(fw).hasPrefix(letters(w0)) else {
                out.append(Point(group: "del-wrong"))
                continue
            }
            guard let same else {
                out.append(Point(group: "del-not-back"))
                continue
            }
            guard same else {
                out.append(Point(group: "del-other-keys"))
                continue
            }
            let a = mine.count >= 2 ? mine[mine.count - 2] : mine[mine.count - 1]
            out.append(Point(group: "del", window: window(steps, a, j - 1), dt: s.t - steps[mine[mine.count - 1]].t))
        }
        for top in order where !delsIn.contains(top) {
            let idxs = adds[top] ?? []
            for k in 2...4 {
                if idxs.count < k { break }
                let K = idxs[k - 1]
                guard let nxt = ((K + 1)..<max(K + 1, n)).first(where: { x in steps[x].kind == .key && steps[x].keys != steps[x - 1].keys }),
                      steps[nxt].keys > steps[nxt - 1].keys else { continue }
                let w = splitLast(steps[nxt - 1].shown).word
                guard let fw = place(nxt - 1), !letters(w).isEmpty else { continue }
                guard letters(fw).hasPrefix(letters(w)) else {
                    out.append(Point(group: "kept-wrong"))
                    continue
                }
                let win = window(steps, idxs[k - 2], nxt - 1), dt = steps[nxt].t - steps[K].t
                out.append(Point(group: "kept", window: win, dt: dt))
                if dt >= 0.2 { out.append(Point(group: "kept-stop", window: win, dt: dt)) }
            }
        }
        return (out, adds.count)
    }
}
