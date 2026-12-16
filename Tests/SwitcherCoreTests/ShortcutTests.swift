import Testing
import Foundation
import CoreGraphics
@testable import SwitcherCore

@Test func commandTabDefault() {
    #expect(Shortcut.commandTab.keyCode == 48)
    #expect(Shortcut.commandTab.modifiers == [.command])
    #expect(Shortcut.commandTab.displayString == "⌘⇥")
}

@Test func displayOrder() {
    let s = Shortcut(keyCode: 50, modifiers: [.command, .shift, .control, .option], keyLabel: "`")
    #expect(s.displayString == "⌃⌥⇧⌘`")
}

@Test func validity() {
    #expect(Shortcut.commandTab.isValid)
    #expect(!Shortcut(keyCode: 48, modifiers: [], keyLabel: "⇥").isValid)
    #expect(!Shortcut(keyCode: 53, modifiers: [.command], keyLabel: "esc").isValid)
    #expect(!Shortcut(keyCode: 126, modifiers: [.option], keyLabel: "↑").isValid)
}

@Test func fromCGFlags() {
    #expect(ModifierSet(cgFlags: [.maskCommand, .maskShift, .maskAlphaShift]) == [.command, .shift])
}

@Test func carbonFlags() {
    #expect(ModifierSet([.command, .shift]).carbonFlags == 0x300)
    #expect(ModifierSet([.option, .control]).carbonFlags == 0x1800)
}

@Test func codableRoundTrip() throws {
    let data = try JSONEncoder().encode(Shortcut.commandTab)
    #expect(try JSONDecoder().decode(Shortcut.self, from: data) == .commandTab)
}
