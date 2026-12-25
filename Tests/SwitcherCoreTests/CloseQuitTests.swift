import Testing
@testable import SwitcherCore

private let controlTab = Shortcut(keyCode: 48, modifiers: [.control], keyLabel: "⇥")

@Test func commandWAndQAreClassifiedWhileActive() {
    #expect(classify(keyCode: 13, modifiers: [.command], shortcut: .commandTab, isActive: true) == .closeWindow)
    #expect(classify(keyCode: 12, modifiers: [.command], shortcut: .commandTab, isActive: true) == .quitApp)
    #expect(classify(keyCode: 13, modifiers: [.control, .command], shortcut: controlTab, isActive: true) == .closeWindow)
    #expect(classify(keyCode: 12, modifiers: [.control, .command], shortcut: controlTab, isActive: true) == .quitApp)
}

@Test func closeAndQuitRequireCommandWithoutExtraModifiers() {
    #expect(classify(keyCode: 13, modifiers: [.control], shortcut: controlTab, isActive: true) == .other)
    #expect(classify(keyCode: 12, modifiers: [.control], shortcut: controlTab, isActive: true) == .other)
    #expect(classify(keyCode: 12, modifiers: [.command, .shift], shortcut: .commandTab, isActive: true) == .other)
    #expect(classify(keyCode: 13, modifiers: [.command, .option], shortcut: .commandTab, isActive: true) == .other)
}

@Test func closeAndQuitPassThroughWhileInactive() {
    for key: UInt16 in [12, 13] {
        let d = tapKeyDownDecision(keyCode: key, modifiers: [.command], shortcut: .commandTab, isActive: false)
        #expect(d.input == nil)
        #expect(!d.swallow)
    }
}

@Test func triggerKeyWinsOverClose() {
    let s = Shortcut(keyCode: 13, modifiers: [.command], keyLabel: "W")
    #expect(classify(keyCode: 13, modifiers: [.command], shortcut: s, isActive: true) == .trigger(shift: false))
}

@Test func closeAndQuitIgnoreRepeat() {
    #expect(!KeyInput.closeWindow.allowsRepeat)
    #expect(!KeyInput.quitApp.allowsRepeat)
    #expect(KeyInput.down.allowsRepeat)
    #expect(KeyInput.trigger(shift: false).allowsRepeat)
}

@Test func closeAndQuitKeepPanelActive() {
    var sm = SwitchStateMachine()
    do { let r = sm.handle(.quitApp, itemCount: 3); #expect(r == .none) }
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.closeWindow, itemCount: 3); #expect(r == .close(index: 1)) }
    do { let r = sm.handle(.quitApp, itemCount: 3); #expect(r == .quit(index: 1)) }
    #expect(sm.isActive)
    #expect(sm.selected == 1)
}

@Test func listChangeMovesSelectionOrCancels() {
    var sm = SwitchStateMachine()
    do { let r = sm.listChanged(selected: 0, itemCount: 2); #expect(r == .none) }
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.listChanged(selected: 0, itemCount: 2); #expect(r == .show(selected: 0)) }
    #expect(sm.selected == 0)
    do { let r = sm.listChanged(selected: 0, itemCount: 0); #expect(r == .cancel) }
    #expect(!sm.isActive)
}

private func rows(_ ids: [UInt32]) -> [WindowItem] {
    ids.map { WindowItem(windowID: $0, pid: 1, appName: "", title: "") }
}

@Test func removingGoneKeepsSelectionOnSameRowOrNext() {
    func run(_ selected: Int, gone: Set<UInt32>) -> ([UInt32?], Int) {
        let r = removingGone(rows([1, 2, 3, 4]), selected: selected) { !gone.contains($0.windowID!) }
        return (r.items.map(\.windowID), r.selected)
    }
    #expect(run(1, gone: [2]) == ([1, 3, 4], 1))      // 選択行が消えたら次の行
    #expect(run(3, gone: [4]) == ([1, 2, 3], 2))      // 末尾なら前の行
    #expect(run(2, gone: [1]) == ([2, 3, 4], 1))      // 上の行が消えても同じ行を追う
    #expect(run(1, gone: [3, 4]) == ([1, 2], 1))
    #expect(run(1, gone: [1, 2, 3, 4]) == ([], 0))
}

@Test func hoveredRowIsTheTargetOfCloseAndQuit() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.closeWindow, itemCount: 3, hovered: 2); #expect(r == .close(index: 2)) }
    do { let r = sm.handle(.quitApp, itemCount: 3, hovered: 0); #expect(r == .quit(index: 0)) }
    do { let r = sm.handle(.closeWindow, itemCount: 3, hovered: nil); #expect(r == .close(index: 1)) }
    do { let r = sm.handle(.closeWindow, itemCount: 3, hovered: 3); #expect(r == .none) }
}

/// 切り替え先は、マウスを乗せていても青い選択行のまま
@Test func hoverDoesNotAffectSelectionOrCommit() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    _ = sm.handle(.closeWindow, itemCount: 3, hovered: 2)
    #expect(sm.selected == 1)
    do { let r = sm.handle(.modifiersReleased, itemCount: 3, hovered: 2); #expect(r == .commit(index: 1)) }
}
