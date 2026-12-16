import Foundation

public struct StoredSettings: Equatable, Sendable {
    public var shortcut: Shortcut
    public var scope: WindowScope
    public var includeFullscreen: Bool
    /// パネル全体の倍率(1.0 = 幅 640pt・行 40pt・アイコン 32pt・文字 13pt)
    public var panelScale: Double
    /// ウィンドウを 1 つも持たないアプリを一覧に出すか
    public var includeWindowless: Bool
    /// ウィンドウはあるが全部が範囲外のアプリを、アプリ行として出すか
    public var includeOutOfScopeApps: Bool

    public static let panelScaleRange: ClosedRange<Double> = 1.0...2.0

    public init(shortcut: Shortcut, scope: WindowScope, includeFullscreen: Bool, panelScale: Double = 1.25, includeWindowless: Bool = true, includeOutOfScopeApps: Bool = true) {
        self.shortcut = shortcut
        self.scope = scope
        self.includeFullscreen = includeFullscreen
        self.panelScale = panelScale
        self.includeWindowless = includeWindowless
        self.includeOutOfScopeApps = includeOutOfScopeApps
    }

    public static let defaults = StoredSettings(
        shortcut: Shortcut(keyCode: 48, modifiers: [.control], keyLabel: "⇥"),
        scope: .includeMinimizedHidden,
        includeFullscreen: true,
        panelScale: 1.25,
        includeWindowless: true,
        includeOutOfScopeApps: true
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
        if d.object(forKey: "includeWindowless") != nil { s.includeWindowless = d.bool(forKey: "includeWindowless") }
        if d.object(forKey: "includeOutOfScopeApps") != nil { s.includeOutOfScopeApps = d.bool(forKey: "includeOutOfScopeApps") }
        if d.object(forKey: "panelScale") != nil {
            let v = d.double(forKey: "panelScale")
            if StoredSettings.panelScaleRange.contains(v) { s.panelScale = v }
        }
        return s
    }

    public static func save(_ s: StoredSettings, to d: UserDefaults) {
        if let data = try? JSONEncoder().encode(s.shortcut) { d.set(data, forKey: "shortcut") }
        d.set(s.scope.rawValue, forKey: "scope")
        d.set(s.includeFullscreen, forKey: "includeFullscreen")
        d.set(s.panelScale, forKey: "panelScale")
        d.set(s.includeWindowless, forKey: "includeWindowless")
        d.set(s.includeOutOfScopeApps, forKey: "includeOutOfScopeApps")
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
