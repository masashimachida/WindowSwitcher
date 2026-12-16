import Foundation
import ServiceManagement
import SwitcherCore

@MainActor
final class Settings: ObservableObject {
    private let defaults: UserDefaults

    @Published var shortcut: Shortcut { didSet { save() } }
    @Published var scope: WindowScope { didSet { save() } }
    @Published var includeFullscreen: Bool { didSet { save() } }
    @Published var panelScale: Double { didSet { save() } }
    @Published var includeWindowless: Bool { didSet { save() } }
    @Published var includeOutOfScopeApps: Bool { didSet { save() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let s = SettingsStorage.load(from: defaults)
        shortcut = s.shortcut
        scope = s.scope
        includeFullscreen = s.includeFullscreen
        panelScale = s.panelScale
        includeWindowless = s.includeWindowless
        includeOutOfScopeApps = s.includeOutOfScopeApps
    }

    var listOptions: ListOptions { ListOptions(scope: scope, includeFullscreen: includeFullscreen, includeWindowless: includeWindowless, includeOutOfScopeApps: includeOutOfScopeApps) }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("WindowSwitcher: ログイン項目の変更に失敗: \(error)")
            }
            objectWillChange.send()
        }
    }

    private func save() {
        SettingsStorage.save(StoredSettings(shortcut: shortcut, scope: scope, includeFullscreen: includeFullscreen, panelScale: panelScale, includeWindowless: includeWindowless, includeOutOfScopeApps: includeOutOfScopeApps), to: defaults)
    }
}
