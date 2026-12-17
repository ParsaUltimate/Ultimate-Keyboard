// Key codes, the layouts and the home-row scheme (the same table as the decoder's keymap.py).
import Foundation

struct Modifiers: OptionSet, Hashable {
    let rawValue: Int
    static let shift = Modifiers(rawValue: 1)
    static let control = Modifiers(rawValue: 2)
    static let option = Modifiers(rawValue: 4)
    static let command = Modifiers(rawValue: 8)
    static let capsLock = Modifiers(rawValue: 16)
    static let function = Modifiers(rawValue: 32)
    static let shortcut: Modifiers = [.control, .option, .command]
}

struct KeyInput {
    var keyCode: UInt16
    var modifiers: Modifiers = []
    var character: Character?
}

enum Keys {
    static let backspace: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let leftShift: UInt16 = 56
    static let rightShift: UInt16 = 60
    static let leftShiftBit: UInt64 = 0x2
    static let rightShiftBit: UInt64 = 0x4
    static let returnKey: UInt16 = 36
    static let escape: UInt16 = 53
    static let keypadEnter: UInt16 = 76
    static let space: UInt16 = 49
    static let w: UInt16 = 13

    static let home: [UInt16: Character] = [0: "a", 1: "s", 2: "e", 3: "t", 5: "g", 4: "y", 38: "n", 40: "i", 37: "o", 41: "h"]
    static let homeKeys: Set<Character> = Set("asetgynioh")

    static let layoutName: String = (UserDefaults.standard.string(forKey: "layout") ?? "qwerty").lowercased() == "norman" ? "norman" : "qwerty"
    static let normanColumns: [Character: String] = [
        "a": "qaz", "s": "wsx", "e": "dec", "t": "ftv", "g": "kgb",
        "y": "jyp", "n": "unm", "i": "ri,", "o": "lo.", "h": ";h/'",
    ]
    static let qwertyColumns: [Character: String] = [
        "a": "qaz", "s": "wsx", "e": "edc", "t": "rfv", "g": "tgb",
        "y": "yhn", "n": "ujm", "i": "ik,", "o": "ol.", "h": "p;/'",
    ]
    static let columns: [Character: String] = layoutName == "norman" ? normanColumns : qwertyColumns
    static let shifted: [Character: Character] = [":": ";", "?": "/", "\"": "'", "<": ",", ">": "."]

    static let keyOf: [Character: Character] = {
        var m: [Character: Character] = [:]
        for (key, chars) in columns {
            for c in chars {
                m[c] = key
                if c.isLetter { m[Character(c.uppercased())] = key }
            }
        }
        for (s, base) in shifted { m[s] = m[base] }
        return m
    }()

    static let candidates: [Character: Set<Character>] = {
        var m: [Character: Set<Character>] = [:]
        for (c, key) in keyOf { m[key, default: []].insert(c) }
        return m
    }()

    static func encode(_ text: String) -> String { String(text.map { keyOf[$0] ?? $0 }) }

    static let shiftOf: [Character: Character] = Dictionary(uniqueKeysWithValues: shifted.map { ($0.value, $0.key) })

    static func shift(_ c: Character) -> Character {
        if let s = shiftOf[c] { return s }
        let up = c.uppercased()
        return up.count == 1 ? Character(up) : c
    }

    static let homeChar: [Character: Character] = layoutName == "norman"
        ? Dictionary(uniqueKeysWithValues: "asetgynioh".map { ($0, $0) })
        : ["a": "a", "s": "s", "e": "d", "t": "f", "g": "g", "y": "h", "n": "j", "i": "k", "o": "l", "h": ";"]

    static func own(_ c: Character) -> Character { homeChar[c] ?? c }

    static let shiftedColumns: [Character: String] = {
        var m: [Character: String] = [:]
        for (key, chars) in columns {
            let k = own(key)
            var s = String(shift(k))
            for c in chars where c != k { s.append(shift(c)) }
            m[key] = s
        }
        return m
    }()

    static let capsColumns: [Character: String] = {
        var m: [Character: String] = [:]
        for (key, chars) in columns {
            let k = own(key)
            var s = String(k.isLetter ? shift(k) : k)
            for c in chars where c != k { s.append(c.isLetter ? shift(c) : c) }
            m[key] = s
        }
        return m
    }()
    static let capitalSets: Set<String> = Set(shiftedColumns.values).union(capsColumns.values)

    static let norman: [UInt16: (Character, Character)] = [
        12: ("q", "Q"), 13: ("w", "W"), 14: ("d", "D"), 15: ("f", "F"), 17: ("k", "K"), 16: ("j", "J"),
        32: ("u", "U"), 34: ("r", "R"), 31: ("l", "L"), 35: (";", ":"),
        0: ("a", "A"), 1: ("s", "S"), 2: ("e", "E"), 3: ("t", "T"), 5: ("g", "G"), 4: ("y", "Y"),
        38: ("n", "N"), 40: ("i", "I"), 37: ("o", "O"), 41: ("h", "H"), 39: ("'", "\""),
        6: ("z", "Z"), 7: ("x", "X"), 8: ("c", "C"), 9: ("v", "V"), 11: ("b", "B"), 45: ("p", "P"),
        46: ("m", "M"), 43: (",", "<"), 47: (".", ">"), 44: ("/", "?"),
        18: ("1", "!"), 19: ("2", "@"), 20: ("3", "#"), 21: ("4", "$"), 23: ("5", "%"), 22: ("6", "^"),
        26: ("7", "&"), 28: ("8", "*"), 25: ("9", "("), 29: ("0", ")"), 27: ("-", "_"), 24: ("=", "+"),
        33: ("[", "{"), 30: ("]", "}"), 42: ("\\", "|"), 50: ("`", "~"),
    ]

    static let qwerty: [UInt16: (Character, Character)] = [
        12: ("q", "Q"), 13: ("w", "W"), 14: ("e", "E"), 15: ("r", "R"), 17: ("t", "T"), 16: ("y", "Y"),
        32: ("u", "U"), 34: ("i", "I"), 31: ("o", "O"), 35: ("p", "P"),
        0: ("a", "A"), 1: ("s", "S"), 2: ("d", "D"), 3: ("f", "F"), 5: ("g", "G"), 4: ("h", "H"),
        38: ("j", "J"), 40: ("k", "K"), 37: ("l", "L"), 41: (";", ":"), 39: ("'", "\""),
        6: ("z", "Z"), 7: ("x", "X"), 8: ("c", "C"), 9: ("v", "V"), 11: ("b", "B"), 45: ("n", "N"),
        46: ("m", "M"), 43: (",", "<"), 47: (".", ">"), 44: ("/", "?"),
        18: ("1", "!"), 19: ("2", "@"), 20: ("3", "#"), 21: ("4", "$"), 23: ("5", "%"), 22: ("6", "^"),
        26: ("7", "&"), 28: ("8", "*"), 25: ("9", "("), 29: ("0", ")"), 27: ("-", "_"), 24: ("=", "+"),
        33: ("[", "{"), 30: ("]", "}"), 42: ("\\", "|"), 50: ("`", "~"),
    ]

    static let table: [UInt16: (Character, Character)] = layoutName == "norman" ? norman : qwerty

    static let typeable: Set<Character> = Set(table.values.flatMap { [$0.0, $0.1] })
}
