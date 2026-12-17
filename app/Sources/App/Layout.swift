// What each key types under the keyboard layout selected in macOS, read once; the built-in table where it cannot be read.
import Carbon
import CoreGraphics

final class Layout {
    private var table: [UInt16: (Character?, Character?)] = [:]
    private(set) var fromInstalledLayout = false
    private(set) var differences = 0

    init() {
        if let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), let t = Self.read(src), Self.matches(t) {
            table = t
        }
        fromInstalledLayout = !table.isEmpty
        for (code, pair) in Keys.table where table[code]?.0 != pair.0 || table[code]?.1 != pair.1 { differences += 1 }
    }

    static func read(_ src: TISInputSource) -> [UInt16: (Character?, Character?)]? {
        guard let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var table: [UInt16: (Character?, Character?)] = [:]
        data.withUnsafeBytes { raw in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for code in UInt16(0)..<UInt16(128) {
                table[code] = (translate(layout, code, 0), translate(layout, code, UInt32((shiftKey >> 8) & 0xFF)))
            }
        }
        return table.isEmpty ? nil : table
    }

    static func matches(_ t: [UInt16: (Character?, Character?)]) -> Bool {
        for (code, pair) in Keys.table where pair.0.isLetter {
            if t[code]?.0 != pair.0 { return false }
        }
        return true
    }

    private static func translate(_ layout: UnsafePointer<UCKeyboardLayout>, _ code: UInt16, _ mods: UInt32) -> Character? {
        var dead: UInt32 = 0
        var len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), mods, UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &len, &chars)
        guard status == noErr, len == 1, let s = Unicode.Scalar(chars[0]) else { return nil }
        guard s.value >= 0x20, s.value != 0x7F, !(0xF700...0xF8FF).contains(s.value) else { return nil }
        return Character(s)
    }

    func character(keyCode: UInt16, shift: Bool) -> Character? {
        if fromInstalledLayout, let t = table[keyCode] { return shift ? t.1 : t.0 }
        return Keys.table[keyCode].map { shift ? $0.1 : $0.0 }
    }

    func input(keyCode: UInt16, flags f: CGEventFlags) -> KeyInput {
        var m: Modifiers = []
        if f.contains(.maskShift) { m.insert(.shift) }
        if f.contains(.maskControl) { m.insert(.control) }
        if f.contains(.maskAlternate) { m.insert(.option) }
        if f.contains(.maskCommand) { m.insert(.command) }
        if f.contains(.maskAlphaShift) { m.insert(.capsLock) }
        if f.contains(.maskSecondaryFn) { m.insert(.function) }
        return KeyInput(keyCode: keyCode, modifiers: m, character: character(keyCode: keyCode, shift: m.contains(.shift)))
    }

    static func layoutSelected() -> Bool {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), let t = read(src) else { return false }
        return matches(t)
    }
}
