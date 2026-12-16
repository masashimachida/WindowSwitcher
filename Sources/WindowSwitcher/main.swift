import AppKit
import SwitcherCore

let args = CommandLine.arguments

/// デバッグ用 CLI: --dump-windows
@MainActor func runDebugCommand() -> Bool {
    if args.contains("--dump-windows") {
        print("private API:", PrivateAPI.availability().filter { !$0.value }.keys.sorted().joined(separator: ", ").ifEmpty("all available"))
        print("AX trusted:", AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary))
        let store = WindowStore(optionsProvider: { ListOptions(scope: .allSpaces, includeFullscreen: true) })
        let t0 = ContinuousClock.now
        store.start()
        print("start:", ContinuousClock.now - t0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        for w in store.currentList() {
            print([w.windowID.map(String.init) ?? "-", String(w.pid), w.appName, w.title, w.statusLabel ?? ""].joined(separator: "\t"))
        }
        return true
    }
    if let i = args.firstIndex(of: "--activate"), i + 1 < args.count, let id = UInt32(args[i + 1]) {
        let store = WindowStore(optionsProvider: { ListOptions(scope: .allSpaces, includeFullscreen: true) })
        store.start()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let item = store.currentList().first(where: { $0.windowID == id }) else {
            print("window \(id) not found")
            return true
        }
        let t0 = ContinuousClock.now
        WindowActivator.activate(item, element: store.element(for: id))
        print("activate:", ContinuousClock.now - t0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return true
    }
    return false
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

if MainActor.assumeIsolated({ runDebugCommand() }) { exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
