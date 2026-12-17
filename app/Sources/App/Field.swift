// Where the keys go and where the caret is: the Spotlight panel from the window server, other fields through Accessibility.
import ApplicationServices
import Cocoa

final class FieldWatch: TailField {
    struct Reading {
        let pid: pid_t
        let element: AXUIElement
        let caret: Int
        let selection: Int
        let characters: Int?
        let role: String?
        let subrole: String?
        let inSpotlight: Bool
    }

    static let spotlightHosts = ["com.apple.campo", "com.apple.Spotlight"]
    static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "org.tabby", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "com.github.wez.wezterm", "org.alacritty", "io.alacritty", "dev.warp.Warp-Stable", "co.zeit.hyper",
    ]

    private(set) var lastNote = ""
    private(set) var lastMs = 0.0

    private enum Kind { case native, browserEngine, terminal }
    private var kinds: [String: Kind] = [:]
    private let kindQueue = DispatchQueue(label: "homerow.field.kind")
    private var checking: Set<String> = []
    private var hostPids: [pid_t] = []
    private var hostsReadAt: TimeInterval = -1000
    private var panelWindows: [CGWindowID] = []
    private var scannedAt: TimeInterval = -1000
    private var shown: (at: TimeInterval, pid: pid_t?) = (-1000, nil)
    private var observers: [NSObjectProtocol] = []
    private var tailElement: AXUIElement?
    private var selectable: (element: AXUIElement, ok: Bool)?

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if let id = app?.bundleIdentifier, Self.spotlightHosts.contains(id) { self?.hostsReadAt = -1000 }
                if let app, let id = app.bundleIdentifier, AuthGuard.apps.contains(id) {
                    if name == NSWorkspace.didTerminateApplicationNotification {
                        self?.authPids.remove(app.processIdentifier)
                    } else {
                        self?.authPids.insert(app.processIdentifier)
                    }
                }
            })
        }
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                            queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                if let id = app.bundleIdentifier, AuthGuard.apps.contains(id) { self?.authPids.insert(app.processIdentifier) }
                _ = self?.kind(of: app)
            }
        })
        authPids = Set(NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(AuthGuard.apps.contains) == true }
            .map(\.processIdentifier))
        if let app = NSWorkspace.shared.frontmostApplication { _ = kind(of: app) }
        _ = spotlightShown()
    }

    deinit {
        for o in observers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
    }

    func spotlightShown() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now - hostsReadAt > 30 || hostPids.isEmpty && now - hostsReadAt > 2 {
            let pids = Self.spotlightHosts.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
                .map(\.processIdentifier)
            if pids != hostPids { panelWindows = []; scannedAt = -1000 }
            hostPids = pids
            hostsReadAt = now
        }
        guard !hostPids.isEmpty else { return record(now, nil) }
        if panelWindows.isEmpty && now - scannedAt > 2 { scan(now) }
        guard !panelWindows.isEmpty else { return record(now, nil) }
        var pointers = panelWindows.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let ids = CFArrayCreate(nil, &pointers, pointers.count, nil),
              let found = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]] else { return record(now, nil) }
        if found.count < panelWindows.count { scannedAt = -1000; panelWindows = [] }
        for w in found where Self.isShowingPanel(w) {
            return record(now, (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value)
        }
        return record(now, nil)
    }

    private(set) var frontOwner: pid_t?
    private(set) var frontUnder: [Int] = []
    private static let underMost = 8
    private var frontStack: [[String: Any]] = []

    func window(framed f: CGRect) -> Int? {
        for w in frontStack {
            guard let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: d as CFDictionary) else { continue }
            if abs(r.minX - f.minX) <= 2 && abs(r.minY - f.minY) <= 2 && abs(r.width - f.width) <= 2 && abs(r.height - f.height) <= 2 {
                return (w[kCGWindowNumber as String] as? NSNumber)?.intValue
            }
        }
        return nil
    }

    private(set) var authUp = false
    private var authPids: Set<pid_t> = []

    func readAuth() {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        authUp = AuthGuard.authWindowUp(list.map { w in
            AuthGuard.Window(layer: (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                             pid: (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0,
                             name: w[kCGWindowOwnerName as String] as? String)
        }, authPids: authPids)
    }

    private(set) var panelWhole = false

    func frontWindowAndSpotlight(coming: Bool = false) -> (frontWindow: Int?, spotlightShown: Bool) {
        frontOwner = nil
        panelWhole = false
        frontUnder = []
        frontStack = []
        let now = ProcessInfo.processInfo.systemUptime
        if now - hostsReadAt > 30 || hostPids.isEmpty && now - hostsReadAt > 2 { _ = spotlightShown() }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let pids = Set(hostPids)
        var panel: pid_t?
        var auth = false
        defer { authUp = auth }
        for (i, w) in list.enumerated() {
            let layer = (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            if !auth, layer >= 0, AuthGuard.isAuth(layer: layer, pid: (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0,
                                                    name: w[kCGWindowOwnerName as String] as? String, authPids: authPids) {
                auth = true
            }
            if layer == 0 {
                _ = record(now, panel)
                frontOwner = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
                frontStack = [w]
                for u in list[(i + 1)...].prefix(Self.underMost) {
                    guard (u[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                          (u[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == frontOwner,
                          let n = (u[kCGWindowNumber as String] as? NSNumber)?.intValue else { break }
                    frontUnder.append(n)
                    frontStack.append(u)
                }
                return ((w[kCGWindowNumber as String] as? NSNumber)?.intValue, panel != nil)
            }
            if panel == nil, let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pids.contains(pid),
               Self.isShowingPanel(w, coming: coming) {
                panel = pid
                panelWhole = Self.isShowingPanel(w)
            }
        }
        _ = record(now, panel)
        return (nil, panel != nil)
    }

    private func record(_ now: TimeInterval, _ pid: pid_t?) -> Bool {
        shown = (now, pid)
        return pid != nil
    }

    private func scan(_ now: TimeInterval) {
        scannedAt = now
        let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let pids = Set(hostPids)
        panelWindows = all.compactMap { w in
            guard let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pids.contains(pid),
                  Self.isPanelSized(w) else { return nil }
            return (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        }
    }

    private static func isPanelSized(_ w: [String: Any]) -> Bool {
        let layer = (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        let width = (bounds["Width"] as? NSNumber)?.doubleValue ?? 0
        let height = (bounds["Height"] as? NSNumber)?.doubleValue ?? 0
        return layer > 0 && layer != 25 && width >= 200 && height >= 30
    }

    private static func isShowingPanel(_ w: [String: Any], coming: Bool = false) -> Bool {
        let onScreen = (w[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
        let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0
        return onScreen && (coming || alpha >= 0.9) && isPanelSized(w)
    }

    func caret(budget: TimeInterval) -> Int? {
        read(budget: budget)?.caret
    }

    func read(budget: TimeInterval) -> Reading? {
        let t0 = ProcessInfo.processInfo.systemUptime
        let deadline = t0 + budget
        defer { lastMs = (ProcessInfo.processInfo.systemUptime - t0) * 1000 }
        guard let (pid, element, inSpotlight) = focusedField(until: deadline) else { return nil }
        func left() -> Float { Float(deadline - ProcessInfo.processInfo.systemUptime) }
        guard left() > 0.0005 else { lastNote = "budget"; return nil }
        AXUIElementSetMessagingTimeout(element, left())
        let names = [kAXSelectedTextRangeAttribute, kAXRoleAttribute, kAXSubroleAttribute,
                     kAXNumberOfCharactersAttribute] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(rawValue: 0),
                                                     &values) == .success,
              let list = values as? [AnyObject], list.count == 4 else {
            lastNote = left() > 0 ? "unreadable" : "budget"
            return nil
        }
        var range = CFRange()
        let r = list[0] as CFTypeRef
        guard CFGetTypeID(r) == AXValueGetTypeID(), AXValueGetType(r as! AXValue) == .cfRange,
              AXValueGetValue(r as! AXValue, .cfRange, &range) else {
            lastNote = "no-caret"
            return nil
        }
        return Reading(pid: pid, element: element, caret: range.location, selection: range.length,
                       characters: (list[3] as? NSNumber)?.intValue, role: list[1] as? String,
                       subrole: list[2] as? String, inSpotlight: inSpotlight)
    }

    private func focusedField(until deadline: TimeInterval) -> (pid: pid_t, element: AXUIElement, inSpotlight: Bool)? {
        lastNote = ""
        let t0 = ProcessInfo.processInfo.systemUptime
        if t0 - shown.at > 0.05 { _ = spotlightShown() }
        let pid: pid_t
        let inSpotlight: Bool
        if let p = shown.pid {
            pid = p
            inSpotlight = true
        } else {
            guard let app = NSWorkspace.shared.frontmostApplication else { lastNote = "no-front-app"; return nil }
            switch kind(of: app) {
            case .native?: break
            case .browserEngine?: lastNote = "not-native"; return nil
            case .terminal?: lastNote = "terminal"; return nil
            case nil: lastNote = "app-not-checked-yet"; return nil
            }
            pid = app.processIdentifier
            inSpotlight = false
        }
        func left() -> Float { Float(deadline - ProcessInfo.processInfo.systemUptime) }
        guard left() > 0.0005 else { lastNote = "budget"; return nil }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, left())
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else {
            lastNote = left() > 0 ? "no-focused-field" : "budget"
            return nil
        }
        return (pid, f as! AXUIElement, inSpotlight)
    }

    var panelPid: pid_t? {
        if ProcessInfo.processInfo.systemUptime - shown.at > 0.05 { _ = spotlightShown() }
        return shown.pid
    }

    static func readText(pid: pid_t, timeout: TimeInterval) -> FieldText? {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        func left() -> Float { Float(deadline - ProcessInfo.processInfo.systemUptime) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, left())
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID(), left() > 0.0005 else { return nil }
        let element = f as! AXUIElement
        AXUIElementSetMessagingTimeout(element, left())
        let names = [kAXValueAttribute, kAXSelectedTextRangeAttribute] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(rawValue: 0),
                                                     &values) == .success,
              let list = values as? [AnyObject], list.count == 2, let text = list[0] as? String else { return nil }
        var range = CFRange()
        let v = list[1] as CFTypeRef
        guard CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .cfRange,
              AXValueGetValue(v as! AXValue, .cfRange, &range) else { return nil }
        return FieldText(text: text, caret: range.location, selection: range.length)
    }

    func tailState(until deadline: TimeInterval) -> FieldState? {
        let left = deadline - ProcessInfo.processInfo.systemUptime
        guard left > 0.0005, let r = read(budget: left) else { return nil }
        tailElement = r.element
        return FieldState(caret: r.caret, selection: r.selection, characters: r.characters)
    }

    func tailSelect(location: Int, length: Int, until deadline: TimeInterval) -> FieldState? {
        guard let e = tailElement else { return nil }
        func left() -> Float { Float(deadline - ProcessInfo.processInfo.systemUptime) }
        if selectable.map({ CFEqual($0.element, e) }) != true {
            guard left() > 0.0005 else { lastNote = "budget"; return nil }
            AXUIElementSetMessagingTimeout(e, left())
            var settable = DarwinBoolean(false)
            let asked = AXUIElementIsAttributeSettable(e, kAXSelectedTextRangeAttribute as CFString, &settable)
            guard asked == .success else { lastNote = left() > 0 ? "unreadable" : "budget"; return nil }
            selectable = (e, settable.boolValue)
        }
        guard selectable?.ok == true else { lastNote = "selection-not-settable"; return nil }
        guard left() > 0.0005 else { lastNote = "budget"; return nil }
        var range = CFRange(location: location, length: length)
        guard let value = AXValueCreate(.cfRange, &range) else { return nil }
        AXUIElementSetMessagingTimeout(e, left())
        guard AXUIElementSetAttributeValue(e, kAXSelectedTextRangeAttribute as CFString, value) == .success else {
            lastNote = left() > 0 ? "selection-not-set" : "budget"
            return nil
        }
        let asked = FieldState(caret: location, selection: length, characters: nil)
        guard left() > 0.0005 else { lastNote = "selection-unverified"; return asked }
        AXUIElementSetMessagingTimeout(e, left())
        let names = [kAXSelectedTextRangeAttribute, kAXNumberOfCharactersAttribute] as CFArray
        var values: CFArray?
        var got = CFRange()
        guard AXUIElementCopyMultipleAttributeValues(e, names, AXCopyMultipleAttributeOptions(rawValue: 0),
                                                     &values) == .success,
              let list = values as? [AnyObject], list.count == 2, CFGetTypeID(list[0]) == AXValueGetTypeID(),
              AXValueGetValue(list[0] as! AXValue, .cfRange, &got) else {
            lastNote = "selection-unverified"
            return asked
        }
        return FieldState(caret: got.location, selection: got.length, characters: (list[1] as? NSNumber)?.intValue)
    }

    private func kind(of app: NSRunningApplication) -> Kind? {
        if let id = app.bundleIdentifier, Self.terminals.contains(id) { return .terminal }
        guard let path = app.bundleURL?.path else { return nil }
        if let k = kinds[path] { return k }
        if !checking.contains(path) {
            checking.insert(path)
            kindQueue.async { [weak self] in
                let k = Self.browserEngine(path) ? Kind.browserEngine : Kind.native
                DispatchQueue.main.async {
                    self?.kinds[path] = k
                    self?.checking.remove(path)
                }
            }
        }
        return nil
    }

    private static func browserEngine(_ path: String) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: path + "/Contents/MacOS/XUL") { return true }
        let frameworks = path + "/Contents/Frameworks"
        guard let names = try? fm.contentsOfDirectory(atPath: frameworks) else { return false }
        let marks = ["Electron", "Chromium", "Chrome", "CEF", "XUL", "Edge", "Brave", "Opera", "Vivaldi"]
        if names.contains(where: { n in marks.contains { n.contains($0) } }) { return true }
        if let e = fm.enumerator(atPath: frameworks) {
            while let p = e.nextObject() as? String {
                if p.hasSuffix("Helper (Renderer).app") { return true }
                if e.level >= 4 { e.skipDescendants() }
            }
        }
        return false
    }
}
