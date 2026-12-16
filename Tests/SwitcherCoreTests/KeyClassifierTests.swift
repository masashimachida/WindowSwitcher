import Testing
@testable import SwitcherCore

@Test func classifyInactive() {
    let s = Shortcut.commandTab
    #expect(classify(keyCode: 48, modifiers: [.command], shortcut: s, isActive: false) == .trigger(shift: false))
    #expect(classify(keyCode: 48, modifiers: [.command, .shift], shortcut: s, isActive: false) == .trigger(shift: true))
    #expect(classify(keyCode: 48, modifiers: [.command, .option], shortcut: s, isActive: false) == nil)
    #expect(classify(keyCode: 0, modifiers: [.command], shortcut: s, isActive: false) == nil)
    #expect(classify(keyCode: 53, modifiers: [.command], shortcut: s, isActive: false) == nil)
}

@Test func classifyActive() {
    let s = Shortcut.commandTab
    #expect(classify(keyCode: 48, modifiers: [.command], shortcut: s, isActive: true) == .trigger(shift: false))
    #expect(classify(keyCode: 48, modifiers: [.command, .shift], shortcut: s, isActive: true) == .trigger(shift: true))
    #expect(classify(keyCode: 126, modifiers: [.command], shortcut: s, isActive: true) == .up)
    #expect(classify(keyCode: 125, modifiers: [.command], shortcut: s, isActive: true) == .down)
    #expect(classify(keyCode: 53, modifiers: [.command], shortcut: s, isActive: true) == .escape)
    #expect(classify(keyCode: 0, modifiers: [.command], shortcut: s, isActive: true) == .other)
}

@Test func shortcutWithShiftNeverReverses() {
    let s = Shortcut(keyCode: 48, modifiers: [.command, .shift], keyLabel: "⇥")
    #expect(classify(keyCode: 48, modifiers: [.command, .shift], shortcut: s, isActive: false) == .trigger(shift: false))
    #expect(classify(keyCode: 48, modifiers: [.command, .shift], shortcut: s, isActive: true) == .trigger(shift: false))
}

@Test func releaseDetection() {
    #expect(isModifierReleased(current: [], shortcut: .commandTab))
    #expect(isModifierReleased(current: [.shift], shortcut: .commandTab))
    #expect(!isModifierReleased(current: [.command], shortcut: .commandTab))
    let s = Shortcut(keyCode: 48, modifiers: [.command, .option], keyLabel: "⇥")
    #expect(!isModifierReleased(current: [.option], shortcut: s))
    #expect(isModifierReleased(current: [], shortcut: s))
}
