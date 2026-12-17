// Which page a browser shows (its host only). Naimer Keyboard never starts it: nothing in it runs.
import Foundation

final class SiteWatch {
    var onPage: ((_ host: String, _ typed: String?) -> Void)?
    var onCount: ((String) -> Void)?
    var onTime: ((_ ms: Double) -> Void)?

    init() {}

    func stop() {}

    func front(_ pid: pid_t, _ browser: PageBrowser?) {}

    func key(at time: TimeInterval) {}

    func typing(_ on: Bool) {}

    func returned(_ word: String?, at: TimeInterval) {}
}
