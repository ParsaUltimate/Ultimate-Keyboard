// How each correction reaches the field: typed over a selection where a suggestion may show, else Backspaces and text.
import Foundation

struct Delivery: Equatable {
    enum First: Equatable { case nothing, forwardDelete, mark }
    var deleteCount: Int
    var text: String
    var forwardDeleteFirst: Bool
    var overSelection: Bool
    var markFirst = false

    enum Stroke: Equatable { case forwardDelete, backspace, text(Character) }

    static func strokes(deleteCount d: Int, text: String, forwardDeleteFirst: Bool, mark: Character?) -> [Stroke] {
        var out: [Stroke] = []
        var n = max(0, d)
        if let mark, n > 0 {
            out.append(.text(mark))
            n += 1
        } else if forwardDeleteFirst {
            out.append(.forwardDelete)
        }
        for _ in 0..<n { out.append(.backspace) }
        for c in text { out.append(.text(c)) }
        return out
    }
    func strokes(in browser: String?) -> [Stroke] {
        Self.strokes(deleteCount: deleteCount, text: text, forwardDeleteFirst: forwardDeleteFirst,
                     mark: markFirst ? SuggestingField.mark(in: browser) : nil)
    }
}

enum KeyWay: Equatable {
    case pass
    case swallow
    case deliver(Delivery, thenPass: Bool)
}

struct RouteEnv {
    var field: TailField
    var inFlight: () -> Int
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    var count: (String) -> Void
    var emptied: () -> Void
    var took: (Double, Bool) -> Void = { _, _ in }
}

struct Router {
    private(set) var tails = TailCorrector()
    let typesOver: Bool

    init(typesOver: Bool = true) { self.typesOver = typesOver }

    var typingOver: Bool { tails.owned }

    mutating func key(_ input: KeyInput, typist: Typist, found: SuggestingField, _ env: RouteEnv)
        -> (way: KeyWay, started: Bool, outcome: Outcome) {
        let before = typist.screen
        let wasComposing = typist.isComposing
        let runsBefore = typist.runsEnded
        let outcome = typist.key(input)
        let started = typist.isComposing && (!wasComposing || typist.runsEnded != runsBefore)
        if started && typesOver { tails.runStarted(found) }
        let way: KeyWay
        switch outcome {
        case .pass:
            way = .pass
        case .swallow:
            way = .swallow
        case let .edit(d, text):
            way = .deliver(route(before: before, deleteCount: d, text: text, first: found.first(deleteCount: d), env),
                           thenPass: false)
        case let .editThenPass(d, text):
            way = .deliver(route(before: before, deleteCount: d, text: text, first: found.first(deleteCount: d), env),
                           thenPass: true)
        }
        return (way, started, outcome)
    }

    mutating func route(before: [Character], deleteCount d: Int, text: String, first: Delivery.First,
                        _ env: RouteEnv) -> Delivery {
        let tried = typingOver && d > 0
        let t0 = env.now()
        let c = tails.correct(before: before, deleteCount: d, text: text, field: env.field, inFlight: env.inFlight(),
                              until: t0 + TailSelect.wait, now: env.now, pause: env.pause)
        let way: Delivery
        switch c {
        case .typeOver(let typed):
            env.count("tail-selected")
            if typed.isEmpty { env.emptied() }
            way = Delivery(deleteCount: 0, text: typed, forwardDeleteFirst: typed.isEmpty, overSelection: true)
        case .asBefore(let reason):
            if let reason { env.count(reason) }
            way = Delivery(deleteCount: d, text: text, forwardDeleteFirst: first == .forwardDelete, overSelection: false,
                           markFirst: first == .mark)
        }
        if tried { env.took((env.now() - t0) * 1000, !way.overSelection) }
        return way
    }
}
