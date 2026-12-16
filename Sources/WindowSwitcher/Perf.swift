import os

enum Perf {
    static let logger = Logger(subsystem: "local.window-switcher", category: "perf")

    static func measure(_ label: String, since start: ContinuousClock.Instant) {
        let d = ContinuousClock.now - start
        let ms = Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
        logger.info("\(label, privacy: .public) \(ms, format: .fixed(precision: 2), privacy: .public)ms")
    }
}
