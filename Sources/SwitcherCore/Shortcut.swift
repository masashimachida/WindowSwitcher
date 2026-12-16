import CoreGraphics

public struct ModifierSet: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let command = ModifierSet(rawValue: 1)
    public static let option = ModifierSet(rawValue: 2)
    public static let control = ModifierSet(rawValue: 4)
    public static let shift = ModifierSet(rawValue: 8)

    public init(cgFlags: CGEventFlags) {
        var s: ModifierSet = []
        if cgFlags.contains(.maskCommand) { s.insert(.command) }
        if cgFlags.contains(.maskAlternate) { s.insert(.option) }
        if cgFlags.contains(.maskControl) { s.insert(.control) }
        if cgFlags.contains(.maskShift) { s.insert(.shift) }
        self = s
    }

    /// Carbon の修飾キーフラグ(cmdKey/shiftKey/optionKey/controlKey)
    public var carbonFlags: UInt32 {
        var f: UInt32 = 0
        if contains(.command) { f |= 0x100 }
        if contains(.shift) { f |= 0x200 }
        if contains(.option) { f |= 0x800 }
        if contains(.control) { f |= 0x1000 }
        return f
    }

    /// ⌃⌥⇧⌘ の順
    public var symbols: String {
        var s = ""
        if contains(.control) { s += "⌃" }
        if contains(.option) { s += "⌥" }
        if contains(.shift) { s += "⇧" }
        if contains(.command) { s += "⌘" }
        return s
    }
}

public struct Shortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt16
    public var modifiers: ModifierSet
    public var keyLabel: String

    public init(keyCode: UInt16, modifiers: ModifierSet, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static let commandTab = Shortcut(keyCode: 48, modifiers: [.command], keyLabel: "⇥")

    /// 切り替えモード中に使うキー(esc ↓ ↑)はトリガーにできない
    static let reservedKeyCodes: Set<UInt16> = [53, 125, 126]

    public var isValid: Bool {
        !modifiers.isEmpty && !Self.reservedKeyCodes.contains(keyCode)
    }

    public var displayString: String { modifiers.symbols + keyLabel }
}
