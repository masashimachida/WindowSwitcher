import Testing
@testable import SwitcherCore

@Test func mruTouchMovesToFront() {
    var m = MRUOrder<Int>(); m.appendIfMissing(1); m.appendIfMissing(2); m.touch(2)
    #expect(m.ids == [2, 1])
}

@Test func mruTouchInsertsMissing() {
    var m = MRUOrder<Int>(); m.appendIfMissing(1); m.touch(5)
    #expect(m.ids == [5, 1])
}

@Test func mruAppendIfMissingKeepsExisting() {
    var m = MRUOrder<Int>(); m.touch(1); m.touch(2); m.appendIfMissing(1)
    #expect(m.ids == [2, 1])
}

@Test func mruSortedPutsUnknownLastInInputOrder() {
    var m = MRUOrder<Int>(); m.touch(3)
    #expect(m.sorted([1, 3, 2], id: { $0 }) == [3, 1, 2])
}

@Test func mruRemove() {
    var m = MRUOrder<Int>(); m.touch(1); m.touch(2); m.remove(1)
    #expect(m.ids == [2])
}
