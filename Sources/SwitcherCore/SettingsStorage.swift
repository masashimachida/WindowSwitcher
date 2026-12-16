import Foundation

public struct StoredSettings: Equatable, Sendable {
    public var shortcut: Shortcut
    public var scope: WindowScope
    public var includeFullscreen: Bool

    public init(shortcut: Shortcut, scope: WindowScope, includeFullscreen: Bool) {
        self.shortcut = shortcut
        self.scope = scope
        self.includeFullscreen = includeFullscreen
    }

    public static let defaults = StoredSettings(
        shortcut: Shortcut(keyCode: 48, modifiers: [.control], keyLabel: "⇥"),
        scope: .includeMinimizedHidden,
        includeFullscreen: true
    )
}

/// UserDefaults への保存。キー: shortcut(JSON)、scope、includeFullscreen
public enum SettingsStorage {
    public static func load(from d: UserDefaults) -> StoredSettings {
        var s = StoredSettings.defaults
        if let data = d.data(forKey: "shortcut"),
           let sc = try? JSONDecoder().decode(Shortcut.self, from: data), sc.isValid {
            s.shortcut = sc
        }
        if let raw = d.string(forKey: "scope"), let scope = WindowScope(rawValue: raw) { s.scope = scope }
        if d.object(forKey: "includeFullscreen") != nil { s.includeFullscreen = d.bool(forKey: "includeFullscreen") }
        return s
    }

    public static func save(_ s: StoredSettings, to d: UserDefaults) {
        if let data = try? JSONEncoder().encode(s.shortcut) { d.set(data, forKey: "shortcut") }
        d.set(s.scope.rawValue, forKey: "scope")
        d.set(s.includeFullscreen, forKey: "includeFullscreen")
    }
}

/// ショートカット記録時のキー表示名
public func keyLabel(keyCode: UInt16, characters: String?) -> String {
    switch keyCode {
    case 48: return "⇥"
    case 49: return "Space"
    case 36: return "↩"
    case 51: return "⌫"
    default:
        guard let c = characters?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty,
              c.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            return "Key\(keyCode)"
        }
        return c.uppercased()
    }
}
