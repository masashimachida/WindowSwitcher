public enum SwitchAction: Equatable, Sendable {
    case none
    case show(selected: Int)
    case move(selected: Int)
    case commit(index: Int)
    case cancel
    case close(index: Int)
    case quit(index: Int)
}

public struct SwitchStateMachine {
    public private(set) var isActive = false
    public private(set) var selected = 0

    public init() {}

    /// hovered はマウスを乗せている行。⌘W / ⌘Q の対象だけに使い、選択や切り替え先には影響しない。
    public mutating func handle(_ input: KeyInput, itemCount: Int, hovered: Int? = nil) -> SwitchAction {
        guard isActive else {
            guard case .trigger(let shift) = input, itemCount > 0 else { return .none }
            isActive = true
            selected = shift ? itemCount - 1 : (itemCount >= 2 ? 1 : 0)
            return .show(selected: selected)
        }
        switch input {
        case .trigger(shift: false), .down:
            return move(by: 1, count: itemCount)
        case .trigger(shift: true), .up:
            return move(by: -1, count: itemCount)
        case .escape:
            isActive = false
            return .cancel
        case .modifiersReleased:
            isActive = false
            return .commit(index: selected)
        case .click(let index):
            isActive = false
            return .commit(index: index)
        case .press(let index):
            guard (0..<itemCount).contains(index) else { return .none }
            selected = index
            return .move(selected: index)
        case .closeWindow:
            let target = hovered ?? selected
            return (0..<itemCount).contains(target) ? .close(index: target) : .none
        case .quitApp:
            let target = hovered ?? selected
            return (0..<itemCount).contains(target) ? .quit(index: target) : .none
        case .other:
            return .none
        }
    }

    /// 表示中に一覧の行が減ったとき。空になったら閉じる。
    public mutating func listChanged(selected: Int, itemCount: Int) -> SwitchAction {
        guard isActive else { return .none }
        guard itemCount > 0 else {
            isActive = false
            return .cancel
        }
        self.selected = min(max(selected, 0), itemCount - 1)
        return .show(selected: self.selected)
    }

    private mutating func move(by delta: Int, count: Int) -> SwitchAction {
        guard count > 0 else { return .none }
        selected = ((selected + delta) % count + count) % count
        return .move(selected: selected)
    }
}
