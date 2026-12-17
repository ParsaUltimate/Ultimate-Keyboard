// A correction in such a field, typed over a selection instead of after Backspaces.
import Foundation

struct FieldState: Equatable {
    var caret: Int
    var selection: Int
    var characters: Int?
}

protocol TailField: AnyObject {
    func tailState(until deadline: TimeInterval) -> FieldState?
    func tailSelect(location: Int, length: Int, until deadline: TimeInterval) -> FieldState?
}

enum TailResult: Equatable {
    case selected
    case unavailable
    case notCaughtUp(FieldState?)
    case ahead(FieldState)
    case refused(FieldState?)

    var name: String {
        switch self {
        case .selected: return "selected"
        case .unavailable: return "unavailable"
        case .notCaughtUp: return "not-caught-up"
        case .ahead: return "ahead"
        case .refused: return "refused"
        }
    }
}

enum TailSelect {
    static let wait: TimeInterval = 0.09
    static let between: TimeInterval = 0.001
    static let answer: TimeInterval = 0.25

    static func caughtUp(_ s: FieldState, caret: Int) -> Bool {
        guard s.caret == caret, s.selection >= 0 else { return false }
        guard let n = s.characters else { return s.selection == 0 }
        return s.caret + s.selection == n
    }

    static func end(_ s: FieldState) -> Int { s.characters ?? (s.caret + s.selection) }

    static func run(_ field: TailField, caret: Int, deleting units: Int, until deadline: TimeInterval,
                    now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                    pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) -> TailResult {
        guard units > 0, units <= caret else { return .notCaughtUp(nil) }
        var last: FieldState?
        while true {
            guard let s = field.tailState(until: deadline) else { return last == nil ? .unavailable : .notCaughtUp(last) }
            last = s
            if caughtUp(s, caret: caret) { break }
            if s.caret > caret { return .ahead(s) }
            if now() + between >= deadline { return .notCaughtUp(s) }
            pause(between)
        }
        guard let read = last else { return .notCaughtUp(nil) }
        let location = caret - units
        var length = end(read) - location
        func answerBy() -> TimeInterval { max(deadline, now() + answer) }
        var seen: FieldState?
        for attempt in 0..<2 {
            guard let after = field.tailSelect(location: location, length: length, until: answerBy()) else {
                if attempt == 0 { return .unavailable }
                break
            }
            seen = after
            let reaches = after.characters.map { after.caret + after.selection == $0 } ?? true
            if after.caret == location && after.selection == length && reaches { return .selected }
            if attempt == 0, after.caret == location, let n = after.characters, n > location + length {
                length = n - location
                continue
            }
            break
        }
        let to = seen.map(end) ?? end(read)
        _ = field.tailSelect(location: read.caret, length: max(0, to - read.caret), until: answerBy())
        return .refused(seen)
    }
}

struct TailCorrector {
    private(set) var owned = false

    enum Correction: Equatable {
        case typeOver(String)
        case asBefore(String?)
    }

    mutating func runStarted(_ found: SuggestingField) { owned = found.selects && found.clear }

    mutating func correct(before: [Character], deleteCount: Int, text: String, field: TailField, inFlight: Int,
                          until deadline: TimeInterval,
                          now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                          pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) -> Correction {
        guard owned, deleteCount > 0, deleteCount <= before.count else { return .asBefore(nil) }
        guard inFlight == 0 else {
            owned = false
            return .asBefore("tail-in-flight")
        }
        var d = deleteCount
        var typed = text
        if typed.isEmpty && d < before.count {
            d += 1
            typed = String(before[before.count - d])
        }
        let result = TailSelect.run(field, caret: String(before).utf16.count,
                                    deleting: String(before.suffix(d)).utf16.count, until: deadline,
                                    now: now, pause: pause)
        guard result == .selected else {
            owned = false
            return .asBefore("tail-" + result.name)
        }
        return .typeOver(typed)
    }
}
