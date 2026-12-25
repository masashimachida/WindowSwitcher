/// 上端からの位置 y にある行。行の外なら nil
public func rowIndex(atY y: Double, rowHeight: Double, count: Int) -> Int? {
    guard y >= 0, y < rowHeight * Double(count) else { return nil }
    return Int(y / rowHeight)
}

/// マウスを乗せている行。選択とは独立で、⌘W / ⌘Q ではこの行を選択行より優先する。
/// パネルが出た位置にたまたまマウスがあるだけでは反応せず、マウスが動いてから追いかける。
public struct HoverTracker {
    public private(set) var row: Int?
    private var hasMoved = false

    public init() {}

    public mutating func pointerMoved(to row: Int?) {
        hasMoved = true
        self.row = row
    }

    /// マウスが止まったままリストが動いたとき
    public mutating func scrolled(rowUnderPointer row: Int?) {
        if hasMoved { self.row = row }
    }

    /// キーで選択を動かしたとき。次にマウスが動くまでホバーを外す
    public mutating func selectionMovedByKey() { reset() }

    public mutating func reset() { self = HoverTracker() }
}
