public enum InputSource: Sendable { case tap, carbon }

/// Carbon ホットキーと EventTap の両方から同じキーが届いた場合に 1 回だけにする。
/// 片方の非リピート入力から window 以内に、もう片方から同じ入力が来たら 1 回だけ捨てる。
public struct InputDeduper {
    private struct Pending { var input: KeyInput; var source: InputSource; var time: ContinuousClock.Instant }
    private let window: Duration
    private var pending: [Pending] = []

    public init(window: Duration = .milliseconds(50)) { self.window = window }

    public mutating func accept(_ input: KeyInput, from source: InputSource, at time: ContinuousClock.Instant, isRepeat: Bool) -> Bool {
        if isRepeat { return true }
        pending.removeAll { time - $0.time > window }
        if let i = pending.firstIndex(where: { $0.input == input && $0.source != source }) {
            pending.remove(at: i)
            return false
        }
        pending.append(Pending(input: input, source: source, time: time))
        return true
    }
}
