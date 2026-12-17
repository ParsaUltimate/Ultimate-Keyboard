// Reads the one-line field in front (its role and, unless it is a password field, its text and caret), off the key path.
import Cocoa
import ApplicationServices
import Carbon

final class BarLooker {
    struct Answer {
        var read: BarRead?
        var kind: BarField.Kind?
        var other = false
        var timedOut = false
        var what: String
        var ms: Double = 0
        var elsewhere = false
        var secure = false
    }

    static let askWait: TimeInterval = 0.1
    private let queue = DispatchQueue(label: "homerow.bar-look", qos: .userInitiated)
    private var last: (element: AXUIElement, pid: pid_t, kind: BarField.Kind)?

    func look(pid: pid_t, suggestions: Bool, done: @escaping (Answer) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let t0 = ProcessInfo.processInfo.systemUptime
            var a = self.ask(pid, suggestions)
            a.ms = (ProcessInfo.processInfo.systemUptime - t0) * 1000
            DispatchQueue.main.async { done(a) }
        }
    }

    func forget() { queue.async { [weak self] in self?.last = nil } }

    private func ask(_ pid: pid_t, _ suggestions: Bool) -> Answer {
        if IsSecureEventInputEnabled() { return Answer(what: "secure-input", secure: true) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Float(Self.askWait))
        var f: CFTypeRef?
        let fe = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &f)
        guard fe == .success, let f, CFGetTypeID(f) == AXUIElementGetTypeID() else {
            return Answer(timedOut: fe == .cannotComplete, what: "no-focus")
        }
        var element = f as! AXUIElement
        AXUIElementSetMessagingTimeout(element, Float(Self.askWait))
        var out: CFArray?
        let names = [kAXRoleAttribute, kAXSubroleAttribute, "AXDOMIdentifier"] as CFArray
        let re = AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(rawValue: 0), &out)
        guard re == .success, let a = out as? [AnyObject], a.count == 3, let role = a[0] as? String else {
            return Answer(timedOut: re == .cannotComplete, what: "no-role")
        }
        let subrole = a[1] as? String
        if AboveText.secure(role: role, subrole: subrole) { return Answer(what: "secure-field", secure: true) }
        let kind: BarField.Kind
        var other = false
        var what = "looked"
        if BarField.roles.contains(role) {
            kind = BarField.kind(role: role, subrole: subrole, id: a[2] as? String)
            other = last.map { $0.pid != pid || !CFEqual($0.element, element) } ?? true
            last = (element, pid, kind)
        } else if suggestions, BarField.suggestions.contains(role), let l = last, l.pid == pid {
            element = l.element
            kind = l.kind
            what = "looked-under-suggestion"
        } else {
            return Answer(what: "not-bar", elsewhere: true)
        }
        var late = false
        let r = BarField.read(AXAboveNode(element), wait: Self.askWait, timedOut: &late)
        return Answer(read: r, kind: kind, other: other, timedOut: late, what: what)
    }
}
