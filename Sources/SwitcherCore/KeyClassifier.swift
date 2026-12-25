public enum KeyInput: Equatable, Hashable, Sendable {
    case trigger(shift: Bool)
    case up, down, escape, modifiersReleased, other
    /// マウスのボタンを行の上で押した(まだ切り替えない)
    case press(index: Int)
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

/// EventTap で受けた keyDown をどう扱うか。
/// 非アクティブ時もトリガーは EventTap で受けて飲み込む。macOS は別アプリへ切り替えた直後の
/// 最初の押下で Carbon ホットキーを発火させないことがあるため、Carbon だけに頼らない。
public func tapKeyDownDecision(keyCode: UInt16, modifiers: ModifierSet, shortcut: Shortcut, isActive: Bool) -> (input: KeyInput?, swallow: Bool) {
    if isActive {
        return (classify(keyCode: keyCode, modifiers: modifiers, shortcut: shortcut, isActive: true) ?? .other, true)
    }
    guard let input = classify(keyCode: keyCode, modifiers: modifiers, shortcut: shortcut, isActive: false) else {
        return (nil, false)
    }
    return (input, true)
}
