import Testing
@testable import SwitcherCore

@Test func firstTriggerSelectsSecond() {
    var sm = SwitchStateMachine()
    do { let r = sm.handle(.trigger(shift: false), itemCount: 3); #expect(r == .show(selected: 1)) }
    #expect(sm.isActive)
}

@Test func firstShiftTriggerSelectsLast() {
    var sm = SwitchStateMachine()
    do { let r = sm.handle(.trigger(shift: true), itemCount: 3); #expect(r == .show(selected: 2)) }
}

@Test func singleItemSelectsFirst() {
    var sm = SwitchStateMachine()
    do { let r = sm.handle(.trigger(shift: false), itemCount: 1); #expect(r == .show(selected: 0)) }
}

@Test func emptyListDoesNotActivate() {
    var sm = SwitchStateMachine()
    do { let r = sm.handle(.trigger(shift: false), itemCount: 0); #expect(r == .none) }
    #expect(!sm.isActive)
}

@Test func inactiveIgnoresNonTrigger() {
    var sm = SwitchStateMachine()
    for input: KeyInput in [.up, .down, .escape, .modifiersReleased, .other, .click(index: 0)] {
        do { let r = sm.handle(input, itemCount: 3); #expect(r == .none) }
        #expect(!sm.isActive)
    }
}

@Test func wrapsForwardAndBackward() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.down, itemCount: 3); #expect(r == .move(selected: 2)) }
    do { let r = sm.handle(.trigger(shift: false), itemCount: 3); #expect(r == .move(selected: 0)) }
    do { let r = sm.handle(.trigger(shift: true), itemCount: 3); #expect(r == .move(selected: 2)) }
    do { let r = sm.handle(.up, itemCount: 3); #expect(r == .move(selected: 1)) }
}

@Test func releaseCommits() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.modifiersReleased, itemCount: 3); #expect(r == .commit(index: 1)) }
    #expect(!sm.isActive)
}

@Test func escapeCancels() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.escape, itemCount: 3); #expect(r == .cancel) }
    #expect(!sm.isActive)
}

@Test func clickCommitsIndex() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.click(index: 2), itemCount: 3); #expect(r == .commit(index: 2)) }
    #expect(!sm.isActive)
}

@Test func otherKeyIsSwallowedWhileActive() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.other, itemCount: 3); #expect(r == .none) }
    #expect(sm.isActive)
    #expect(sm.selected == 1)
}

@Test func pressSelectsWithoutCommitting() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.press(index: 2), itemCount: 3); #expect(r == .move(selected: 2)) }
    #expect(sm.isActive)
    do { let r = sm.handle(.modifiersReleased, itemCount: 3); #expect(r == .commit(index: 2)) }
}

@Test func pressOutsideListIsIgnored() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    do { let r = sm.handle(.press(index: 3), itemCount: 3); #expect(r == .none) }
    #expect(sm.selected == 1)
}

@Test func pressWhileInactiveIsIgnored() {
    var sm = SwitchStateMachine()
    do { let r = sm.handle(.press(index: 0), itemCount: 3); #expect(r == .none) }
    #expect(!sm.isActive)
}
