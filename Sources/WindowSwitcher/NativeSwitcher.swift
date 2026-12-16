import SwitcherCore

/// macOS 標準のアプリスイッチャー(cmd+tab)の無効化と復元
@MainActor
enum NativeSwitcher {
    private static let commandTab: Int32 = 1
    private static let commandShiftTab: Int32 = 2

    /// ショートカットが cmd+tab / cmd+shift+tab と重なるときだけ標準を無効化し、それ以外は復元する
    static func disable(for shortcut: Shortcut) {
        let conflicts = shortcut.keyCode == 48 && shortcut.modifiers.subtracting(.shift) == [.command]
        set(enabled: !conflicts)
    }

    static func restore() { set(enabled: true) }

    /// ショートカット記録中は、cmd+tab を記録できるよう標準を一時的に無効化する
    static func suspend() { set(enabled: false) }

    static var isEnabled: Bool? { PrivateAPI.isSymbolicHotKeyEnabled?(commandTab) }

    private static func set(enabled: Bool) {
        guard let f = PrivateAPI.setSymbolicHotKeyEnabled else { return }
        _ = f(commandTab, enabled)
        _ = f(commandShiftTab, enabled)
    }
}
