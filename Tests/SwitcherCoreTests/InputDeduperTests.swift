import Testing
@testable import SwitcherCore

@Test func dedupeDropsMatchingCounterpart() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    do { let r = d.accept(.down, from: .tap, at: t0, isRepeat: false); #expect(r) }
    do { let r = d.accept(.down, from: .carbon, at: t0 + .milliseconds(10), isRepeat: false); #expect(!r) }
    do { let r = d.accept(.down, from: .carbon, at: t0 + .milliseconds(20), isRepeat: false); #expect(r) }
}

@Test func dedupeWorksCarbonFirst() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    do { let r = d.accept(.trigger(shift: false), from: .carbon, at: t0, isRepeat: false); #expect(r) }
    do { let r = d.accept(.trigger(shift: false), from: .tap, at: t0 + .milliseconds(5), isRepeat: false); #expect(!r) }
}

@Test func dedupeExpires() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    do { let r = d.accept(.down, from: .tap, at: t0, isRepeat: false); #expect(r) }
    do { let r = d.accept(.down, from: .carbon, at: t0 + .milliseconds(60), isRepeat: false); #expect(r) }
}

@Test func differentInputsNotDeduped() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    do { let r = d.accept(.down, from: .tap, at: t0, isRepeat: false); #expect(r) }
    do { let r = d.accept(.up, from: .carbon, at: t0 + .milliseconds(5), isRepeat: false); #expect(r) }
}

@Test func repeatsAlwaysPass() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    do { let r = d.accept(.down, from: .tap, at: t0, isRepeat: true); #expect(r) }
    do { let r = d.accept(.down, from: .carbon, at: t0 + .milliseconds(5), isRepeat: false); #expect(r) }
    do { let r = d.accept(.down, from: .tap, at: t0 + .milliseconds(10), isRepeat: true); #expect(r) }
}

@Test func sameSourceNeverDeduped() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    do { let r = d.accept(.down, from: .tap, at: t0, isRepeat: false); #expect(r) }
    do { let r = d.accept(.down, from: .tap, at: t0 + .milliseconds(5), isRepeat: false); #expect(r) }
}
