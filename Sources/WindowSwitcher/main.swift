import AppKit
import SwitcherCore

let args = CommandLine.arguments

/// デバッグ用 CLI: --dump-windows / --activate <windowID> / --close <windowID> / --quit <pid> / --demo-panel / --native-status
@MainActor func runDebugCommand() -> Bool {
    if args.contains("--dump-windows") {
        print("private API:", PrivateAPI.availability().filter { !$0.value }.keys.sorted().joined(separator: ", ").ifEmpty("all available"))
        print("AX trusted:", AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary))
        let store = WindowStore(optionsProvider: { ListOptions(scope: .allSpaces, includeFullscreen: true) })
        let t0 = ContinuousClock.now
        store.start()
        print("spaces: current=\(SpaceInfo.currentSpaceIDs().count) fullscreen=\(SpaceInfo.fullscreenSpaceIDs().count)")
        print("start:", ContinuousClock.now - t0)
        RunLoop.main.run(until: Date().addingTimeInterval( 3.0))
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
    // 閉じる・終了を実行し、一覧から行が消えたか(exists)を表示する
    if let i = args.firstIndex(where: { $0 == "--close" || $0 == "--quit" }), i + 1 < args.count, let n = UInt32(args[i + 1]) {
        let store = WindowStore(optionsProvider: { ListOptions(scope: .allSpaces, includeFullscreen: true) })
        store.start()
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        let closing = args[i] == "--close"
        guard let item = store.currentList().first(where: { closing ? $0.windowID == n : $0.pid == Int32(n) }) else {
            print("\(n) not found")
            return true
        }
        if closing {
            if let element = store.element(for: n) { WindowActivator.close(element) }
        } else {
            WindowActivator.quit(pid: item.pid)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        print("exists:", store.exists(item))
        return true
    }
    if args.contains("--demo-panel") {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let store = WindowStore(optionsProvider: { ListOptions(scope: .includeMinimizedHidden, includeFullscreen: true) })
        store.start()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let panel = SwitcherPanel(icons: IconCache())
        let items = store.currentList()
        panel.prewarm(items: items)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let t0 = ContinuousClock.now
        panel.show(items: items, selected: 1)
        let d = ContinuousClock.now - t0
        Perf.measure("show", since: t0)
        print("show:", d, "items:", items.count)
        for n in 2...4 {
            panel.hide()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let t = ContinuousClock.now
            panel.show(items: store.currentList(), selected: 1)
            print("show#\(n):", ContinuousClock.now - t)
        }
        var sel = 1
        for _ in 0..<10 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            sel = (sel + 1) % max(items.count, 1)
            panel.select(sel)
        }
        return true
    }
    if args.contains("--native-status") {
        print("native cmd+tab enabled:", NativeSwitcher.isEnabled.map(String.init(describing:)) ?? "unknown")
        return true
    }
    return false
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

if MainActor.assumeIsolated({ runDebugCommand() }) { exit(0) }

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
