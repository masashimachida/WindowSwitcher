import Testing
import Foundation
@testable import SwitcherCore

private func freshDefaults() -> UserDefaults {
    let name = "test-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

@Test func defaultsWhenEmpty() {
    let s = SettingsStorage.load(from: freshDefaults())
    #expect(s.shortcut == Shortcut(keyCode: 48, modifiers: [.control], keyLabel: "⇥"))
    #expect(s.scope == .includeMinimizedHidden)
    #expect(s.includeFullscreen == true)
}

@Test func saveAndLoadRoundTrip() {
    let d = freshDefaults()
    let s = StoredSettings(shortcut: .commandTab, scope: .allSpaces, includeFullscreen: false)
    SettingsStorage.save(s, to: d)
    #expect(SettingsStorage.load(from: d) == s)
}

@Test func invalidStoredShortcutFallsBackToDefault() {
    let d = freshDefaults()
    SettingsStorage.save(StoredSettings(shortcut: Shortcut(keyCode: 48, modifiers: [], keyLabel: "⇥"), scope: .allSpaces, includeFullscreen: true), to: d)
    #expect(SettingsStorage.load(from: d).shortcut == StoredSettings.defaults.shortcut)
}

@Test func keyLabels() {
    #expect(keyLabel(keyCode: 48, characters: "\t") == "⇥")
    #expect(keyLabel(keyCode: 49, characters: " ") == "Space")
    #expect(keyLabel(keyCode: 50, characters: "`") == "`")
    #expect(keyLabel(keyCode: 0, characters: "a") == "A")
    #expect(keyLabel(keyCode: 122, characters: nil) == "Key122")
}

@Test func panelScaleDefaultAndRoundTrip() {
    let d = freshDefaults()
    #expect(SettingsStorage.load(from: d).panelScale == 1.25)
    var s = StoredSettings.defaults
    s.panelScale = 1.5
    SettingsStorage.save(s, to: d)
    #expect(SettingsStorage.load(from: d).panelScale == 1.5)
}

@Test func panelScaleOutOfRangeFallsBackToDefault() {
    let d = freshDefaults()
    d.set(5.0, forKey: "panelScale")
    #expect(SettingsStorage.load(from: d).panelScale == 1.25)
    d.set(0.2, forKey: "panelScale")
    #expect(SettingsStorage.load(from: d).panelScale == 1.25)
}

@Test func includeWindowlessDefaultAndRoundTrip() {
    let d = freshDefaults()
    #expect(SettingsStorage.load(from: d).includeWindowless == true)
    var s = StoredSettings.defaults
    s.includeWindowless = false
    SettingsStorage.save(s, to: d)
    #expect(SettingsStorage.load(from: d).includeWindowless == false)
}

@Test func includeOutOfScopeAppsDefaultAndRoundTrip() {
    let d = freshDefaults()
    #expect(SettingsStorage.load(from: d).includeOutOfScopeApps == true)
    var s = StoredSettings.defaults
    s.includeOutOfScopeApps = false
    SettingsStorage.save(s, to: d)
    #expect(SettingsStorage.load(from: d).includeOutOfScopeApps == false)
}
