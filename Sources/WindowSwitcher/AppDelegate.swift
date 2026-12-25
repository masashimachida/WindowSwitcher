import AppKit
import Combine
import SwiftUI
import SwitcherCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let permissionItem = NSMenuItem(title: "アクセシビリティ許可待ち…", action: nil, keyEquivalent: "")
    private var permissionTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    private let settings = Settings()
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    private lazy var store = WindowStore(optionsProvider: { [unowned self] in self.settings.listOptions })
    private let icons = IconCache()
    private lazy var panel = SwitcherPanel(icons: icons)
    private lazy var hotkeys = HotkeyController(shortcut: settings.shortcut) { [unowned self] in self.handle($0) }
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

    /// 起動中にもう一度開かれたら設定画面を出す(メニューバーのアイコンがノッチ等で見えない場合の入口)
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeSwitcher.restore()
    }

    private func startSwitching() {
        store.onChange = { [unowned self] in self.removeGoneRows() }
        store.start()
        panel.onPress = { [unowned self] in self.handle(.press(index: $0)) }
        panel.onClick = { [unowned self] in self.handle(.click(index: $0)) }
        panel.scale = settings.panelScale
        panel.prewarm(items: store.currentList())
        hotkeys.start()
        NativeSwitcher.disable(for: settings.shortcut)
        settings.$panelScale.dropFirst().removeDuplicates().sink { [unowned self] s in
            self.panel.scale = s
            self.panel.prewarm(items: self.store.currentList())
        }.store(in: &cancellables)
        settings.$shortcut.dropFirst().removeDuplicates().sink { [unowned self] s in
            self.hotkeys.update(shortcut: s)
            NativeSwitcher.disable(for: s)
        }.store(in: &cancellables)
    }

    // MARK: - 設定画面

    @objc private func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(settings: settings) { [unowned self] recording in
                // 記録中は現在のショートカットを止め、cmd+tab も記録できるよう標準も止める
                self.hotkeys.isPaused = recording
                if recording { NativeSwitcher.suspend() } else { NativeSwitcher.disable(for: self.settings.shortcut) }
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "WindowSwitcher 設定"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        guard let window = settingsWindow else { return }
        window.center()
        // メニューから呼ばれた場合、メニューが閉じきる前の NSApp.activate() は macOS 14 以降の
        // 協調的アクティベーションで断られて裏に開くことがある。メニューが閉じてから、
        // 他アプリの切り替えと同じ SkyLight 経由で自分自身を前面化する。
        DispatchQueue.main.async {
            window.makeKeyAndOrderFront(nil)
            WindowActivator.bringSelfToFront(windowID: CGWindowID(window.windowNumber))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                Perf.logger.info("settings opened: appActive=\(NSApp.isActive) key=\(window.isKeyWindow)")
            }
        }
    }

    // MARK: - 切り替え

    private func handle(_ input: KeyInput) {
        let t0 = ContinuousClock.now
        if !machine.isActive { currentItems = store.currentList() }
        let action = machine.handle(input, itemCount: currentItems.count, hovered: panel.hoveredRow)
        switch action {
        case .none:
            break
        case .show(let selected):
            panel.show(items: currentItems, selected: selected)
            hotkeys.setActive(true)
            Perf.measure("show", since: t0)
        case .move(let selected):
            // 押した行が端で切れていてもスクロールしない。ボタンを離す前に行がマウスの下から逃げるため
            if case .press = input { panel.select(selected, byKey: false) } else { panel.select(selected) }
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
        case .close(let index):
            guard let id = currentItems[index].windowID, let element = store.element(for: id) else { return }
            WindowActivator.close(element)
        case .quit(let index):
            WindowActivator.quit(pid: currentItems[index].pid)
        }
    }

    /// パネル表示中に閉じた窓・終了したアプリの行を除く。行の追加や並べ替えはしない。
    private func removeGoneRows() {
        guard machine.isActive else { return }
        let r = removingGone(currentItems, selected: machine.selected, exists: store.exists)
        guard r.items.count != currentItems.count else { return }
        currentItems = r.items
        switch machine.listChanged(selected: r.selected, itemCount: r.items.count) {
        case .show(let selected):
            panel.update(items: currentItems, selected: selected)
        case .cancel:
            panel.hide()
            hotkeys.setActive(false)
        default:
            break
        }
    }

    // MARK: - メニュー・終了処理

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.make()
        let menu = NSMenu()
        permissionItem.isEnabled = false
        permissionItem.isHidden = true
        menu.addItem(permissionItem)
        let settingsItem = NSMenuItem(title: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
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
