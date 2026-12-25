import Testing
@testable import SwitcherCore

@Test func rowIndexMapsPositionToRow() {
    #expect(rowIndex(atY: 0, rowHeight: 40, count: 3) == 0)
    #expect(rowIndex(atY: 39.9, rowHeight: 40, count: 3) == 0)
    #expect(rowIndex(atY: 40, rowHeight: 40, count: 3) == 1)
    #expect(rowIndex(atY: 119.9, rowHeight: 40, count: 3) == 2)
}

@Test func rowIndexOutsideRowsIsNil() {
    #expect(rowIndex(atY: -0.1, rowHeight: 40, count: 3) == nil)
    #expect(rowIndex(atY: 120, rowHeight: 40, count: 3) == nil)
    #expect(rowIndex(atY: 0, rowHeight: 40, count: 0) == nil)
}

@Test func hoverFollowsPointer() {
    var h = HoverTracker()
    h.pointerMoved(to: 2)
    #expect(h.row == 2)
    h.pointerMoved(to: nil)
    #expect(h.row == nil)
}

/// パネルが出た位置にたまたまマウスがあるだけでは、色を付けない
@Test func scrollBeforePointerMovesDoesNotHover() {
    var h = HoverTracker()
    h.scrolled(rowUnderPointer: 1)
    #expect(h.row == nil)
}

/// クリックで切り替わる行と色の付く行がずれないよう、スクロールしたらマウスの下の行に付け直す
@Test func scrollAfterPointerMovedUpdatesHover() {
    var h = HoverTracker()
    h.pointerMoved(to: 1)
    h.scrolled(rowUnderPointer: 4)
    #expect(h.row == 4)
}

@Test func resetForgetsPointerMovement() {
    var h = HoverTracker()
    h.pointerMoved(to: 1)
    h.reset()
    #expect(h.row == nil)
    h.scrolled(rowUnderPointer: 1)
    #expect(h.row == nil)
}

/// キーで選択を動かしたらホバーを外し、その後のスクロールでも復活させない(⌘W / ⌘Q の対象を選択行に戻す)
@Test func keyboardMoveClearsHoverUntilPointerMoves() {
    var h = HoverTracker()
    h.pointerMoved(to: 1)
    h.selectionMovedByKey()
    #expect(h.row == nil)
    h.scrolled(rowUnderPointer: 1)
    #expect(h.row == nil)
    h.pointerMoved(to: 2)
    #expect(h.row == 2)
}
