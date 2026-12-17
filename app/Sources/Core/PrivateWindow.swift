// Telling a browser's private windows from its ordinary ones by the window's title, and whether a line typed there is
// learned.
import Foundation

enum PageBrowser {
    case firefox, chrome

    static let all: [String: PageBrowser] = [
        "org.mozilla.firefox": .firefox, "org.mozilla.firefoxdeveloperedition": .firefox, "org.mozilla.nightly": .firefox,
        "com.google.Chrome": .chrome,
    ]

    static func ordinaryFirefox(_ title: String, page name: String) -> Bool { !one(title).isEmpty && names(name).contains(one(title)) }

    static func markedFirefox(_ title: String, page name: String) -> Bool {
        names(name).contains { n in !n.isEmpty && dashes.contains { one(title).hasPrefix("\(n) \($0) ") } }
    }

    private static func one(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private static func names(_ name: String) -> [String] {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.utf16.count > 256 ? [one(n), one(String(decoding: Array(n.utf16.prefix(256)), as: UTF16.self))] : [one(n)]
    }

    static func ordinaryChrome(_ title: String) -> Bool {
        guard let at = title.range(of: "Chrome", options: .backwards), !title.hasPrefix("(\u{0417}\u{043E}\u{0447}\u{0438}\u{043D}) ") else { return false }
        var before = title[..<at.lowerBound]
        if before.hasSuffix("Google ") { before = before.dropLast(7) }
        if before.hasSuffix("I-") { before = before.dropLast(2) }
        if before.last == "\u{201E}" { before = before.dropLast() }
        guard before.last?.isWhitespace == true, let dash = before.dropLast().last, Self.dashes.contains(dash) else { return false }
        var rest = title[at.upperBound...]
        if rest.first == "\u{201C}" { rest = rest.dropFirst() }
        if rest.isEmpty { return true }
        if let c = rest.first, c == ":" || c == "," { return rest.dropFirst().first == " " }
        return rest.first?.isWhitespace == true && rest.dropFirst().first.map { Self.dashes.contains($0) } ?? false
            && rest.dropFirst(2).first?.isWhitespace == true
    }
    static let dashes: Set<Character> = ["-", "\u{2013}", "\u{2014}"]

    static func ordinary(_ b: PageBrowser, title: String, pages: [String]) -> Bool? {
        if b == .chrome { return ordinaryChrome(title) }
        if pages.contains(where: { ordinaryFirefox(title, page: $0) }) { return true }
        return pages.contains(where: { markedFirefox(title, page: $0) }) ? false : nil
    }
}

struct LinePrivacy {
    private var other = false
    private var ordinary = false

    mutating func began() { other = false; ordinary = false }

    mutating func seen(_ told: Bool?) {
        if told == false { other = true } else if told == true { ordinary = true }
    }

    func kept(_ now: Bool?) -> Bool { !other && now != false && (ordinary || now == true) }
}
