public enum KeyInput: Equatable, Hashable, Sendable {
    case trigger(shift: Bool)
    case up, down, escape, modifiersReleased, other
    case click(index: Int)
}

enum KeyCode {
    static let escape: UInt16 = 53
    static let down: UInt16 = 125
    static let up: UInt16 = 126
}

/// キー入力を切り替え操作に分類する。nil は「関係ないので素通し」。
public func classify(keyCode: UInt16, modifiers: ModifierSet, shortcut: Shortcut, isActive: Bool) -> KeyInput? {
    let shiftReverses = !shortcut.modifiers.contains(.shift)
    if !isActive {
        guard keyCode == shortcut.keyCode else { return nil }
        if modifiers == shortcut.modifiers { return .trigger(shift: false) }
        if shiftReverses, modifiers == shortcut.modifiers.union(.shift) { return .trigger(shift: true) }
        return nil
    }
    switch keyCode {
    case shortcut.keyCode: return .trigger(shift: shiftReverses && modifiers.contains(.shift))
    case KeyCode.up: return .up
    case KeyCode.down: return .down
    case KeyCode.escape: return .escape
    default: return .other
    }
}

/// 設定の修飾キーがすべて離れたら true
public func isModifierReleased(current: ModifierSet, shortcut: Shortcut) -> Bool {
    current.intersection(shortcut.modifiers).isEmpty
}
