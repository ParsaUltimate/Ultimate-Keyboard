// Counts for the log about deletes in a run, never what was typed.
import Foundation

struct DeleteWatch {
    struct Snap {
        var typed: [Character]
        var stamps: [Int]
        var screen: [Character]
        var parts: [Part]
        var runs: Int
        var composing: Bool
        init(_ t: Typist) {
            typed = t.typed
            stamps = t.stamps
            screen = t.screen
            parts = t.parts
            runs = t.runsEnded
            composing = t.isComposing
        }
    }

    private struct Pending {
        var counted: Bool
        var expected: [Character]
        var word: Bool
        var panel: Bool
        var runs: Int
    }

    private struct Deleted {
        var at: Int
        var keys: [Character]
        var text: [Character]
        var panel: Bool
        var runs: Int
    }

    private var history: [(keys: Int, screen: [Character])] = []
    static let historyMax = 8
    private var pending: Pending?
    private var deleted: Deleted?

    mutating func key(_ k: KeyInput, before: Snap, after: Snap, panel: Bool) -> [String] {
        var out: [String] = []
        func put(_ name: String, _ inPanel: Bool) { out.append(inPanel ? name + "-panel" : name) }

        if let p = pending {
            if !p.counted && before.composing && before.runs == p.runs && before.screen != p.expected {
                put(p.word ? "word-delete-reshown-later" : "delete-reshown-later", p.panel)
            }
            pending = nil
        }

        let same = before.composing && after.composing && after.runs == before.runs
        let added = after.composing && after.stamps.count == (same ? before.stamps.count : 0) + 1
            && (!same || after.stamps.starts(with: before.stamps))
        let backspace = before.composing && k.keyCode == Keys.backspace
        let isKeyDelete = backspace && k.modifiers.intersection(.shortcut).isEmpty
        let isWordDelete = backspace && k.modifiers.contains(.option) && k.modifiers.intersection([.command, .control]).isEmpty

        if let d = deleted {
            if after.runs != d.runs && before.runs != d.runs {
                deleted = nil
            } else if before.composing && before.runs == d.runs && before.typed.count > d.at {
                var end = d.at
                while end < before.typed.count && before.typed[end] != " " { end += 1 }
                let typesOn = added && same && end == before.typed.count && after.typed.last != " "
                if !typesOn {
                    if Array(before.typed[d.at..<end]) == d.keys {
                        put("retyped-same", d.panel)
                        let r = d.at..<end
                        let still = added && same && after.stamps.count >= end
                            && Array(after.stamps[r]) == Array(before.stamps[r])
                        if Self.text(r, still ? after.parts : before.parts) == d.text { put("retyped-same-text", d.panel) }
                    }
                    deleted = nil
                } else if end - d.at >= d.keys.count {
                    deleted = nil
                }
            } else if before.composing && before.typed.count < d.at {
                deleted = nil
            }
        }

        if isKeyDelete {
            put("delete-key", panel)
            if same {
                let expected = Array(before.screen.dropLast())
                if let older = history.last(where: { $0.keys == before.stamps.count - 1 })?.screen, older != after.screen {
                    put("delete-unlike-before-key", panel)
                }
                let now = after.screen != expected
                if now { put("delete-reshown", panel) }
                pending = Pending(counted: now, expected: expected, word: false, panel: panel, runs: after.runs)
            }
        } else if isWordDelete {
            put("word-delete", panel)
            let n = same ? after.typed.count : 0
            var m = n
            while m < before.typed.count && before.typed[m] != " " { m += 1 }
            if m > n {
                deleted = Deleted(at: n, keys: Array(before.typed[n..<m]), text: Self.text(n..<m, before.parts),
                                  panel: panel, runs: after.runs)
            }
            if same {
                let expected = Array(before.screen.prefix(Self.screenIndex(n, before.parts)))
                let now = after.screen != expected
                if now { put("word-delete-reshown", panel) }
                pending = Pending(counted: now, expected: expected, word: true, panel: panel, runs: after.runs)
            }
        }

        if !same { history = [] }
        if added {
            history.append((same ? before.stamps.count : 0, same ? before.screen : []))
            if history.count > Self.historyMax { history.removeFirst() }
        } else if same {
            let keep = zip(before.stamps, after.stamps).prefix(while: { $0 == $1 }).count
            history.removeAll { $0.keys >= keep }
        }
        return out
    }

    static func text(_ r: Range<Int>, _ parts: [Part]) -> [Character] {
        parts.filter { r.lowerBound <= $0.keys.lowerBound && $0.keys.upperBound <= r.upperBound }.flatMap(\.shown)
    }

    static func screenIndex(_ p: Int, _ parts: [Part]) -> Int {
        parts.filter { $0.keys.upperBound <= p }.reduce(0) { $0 + $1.shown.count }
    }
}
