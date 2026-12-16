import AppKit
import SwitcherCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let permissionItem = NSMenuItem(title: "アクセシビリティ許可待ち…", action: nil, keyEquivalent: "")
    private var permissionTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    private var shortcut = Shortcut(keyCode: 48, modifiers: [.control], keyLabel: "⇥") // 暫定: Task 8 で設定から読む
    private var listOptions = ListOptions(scope: .includeMinimizedHidden, includeFullscreen: true)

    private lazy var store = WindowStore(optionsProvider: { [unowned self] in self.listOptions })
    private let icons = IconCache()
    private lazy var panel = SwitcherPanel(icons: icons)
    private lazy var hotkeys = HotkeyController(shortcut: shortcut) { [unowned self] in self.handle($0) }
    private var machine = SwitchStateMachine()
    private var currentItems: [WindowItem] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        installSignalHandlers()
        // 前回異常終了で無効のまま残っている場合に備えて、まず必ず復元する
        NativeSwitcher.restore()

        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) {
            startSwitching()
        } else {
            permissionItem.isHidden = false
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, AXIsProcessTrusted() else { return }
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.permissionItem.isHidden = true
                    self.startSwitching()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            permissionTimer = timer
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeSwitcher.restore()
    }

    private func startSwitching() {
        store.start()
        panel.onClick = { [unowned self] in self.handle(.click(index: $0)) }
        panel.prewarm(items: store.currentList())
        hotkeys.start()
        NativeSwitcher.disable(for: shortcut)
    }

    // MARK: - 切り替え

    private func handle(_ input: KeyInput) {
        let t0 = ContinuousClock.now
        if !machine.isActive { currentItems = store.currentList() }
        let action = machine.handle(input, itemCount: currentItems.count)
        Perf.logger.info("debug input \(String(describing: input), privacy: .public) -> \(String(describing: action), privacy: .public)")
        switch action {
        case .none:
            break
        case .show(let selected):
            panel.show(items: currentItems, selected: selected)
            hotkeys.setActive(true)
            Perf.measure("show", since: t0)
        case .move(let selected):
            panel.select(selected)
        case .commit(let index):
            panel.hide()
            hotkeys.setActive(false)
            guard currentItems.indices.contains(index) else { return }
            let item = currentItems[index]
            WindowActivator.activate(item, element: item.windowID.flatMap { store.element(for: $0) })
            store.noteActivated(windowID: item.windowID, pid: item.pid)
            Perf.measure("activate", since: t0)
        case .cancel:
            panel.hide()
            hotkeys.setActive(false)
        }
    }

    // MARK: - メニュー・終了処理

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "WindowSwitcher")
        let menu = NSMenu()
        permissionItem.isEnabled = false
        permissionItem.isHidden = true
        menu.addItem(permissionItem)
        menu.addItem(NSMenuItem(title: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    /// kill / Ctrl-C でも標準の cmd+tab を戻してから終了する
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler {
                MainActor.assumeIsolated { NativeSwitcher.restore() }
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }
}
