import AppKit
import ApplicationServices
import SwitcherCore

/// ウィンドウ一覧のキャッシュ。通知で差分更新し、キー押下時は currentList() で描画用の配列を返すだけ。
@MainActor
final class WindowStore {
    private struct Tracked {
        var element: AXUIElement
        var item: WindowItem
    }

    private final class AppEntry {
        let app: NSRunningApplication
        let element: AXUIElement
        var observer: AXObserver?
        init(app: NSRunningApplication, element: AXUIElement) {
            self.app = app
            self.element = element
        }
    }

    /// AX の応答待ちの上限。応答しないアプリでパネルが固まらないようにする。
    static let messagingTimeout: Float = 0.1

    private static let appNotifications = [
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXApplicationHiddenNotification,
        kAXApplicationShownNotification,
        kAXApplicationActivatedNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification,
        kAXTitleChangedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    private let optionsProvider: () -> ListOptions
    private var windows: [CGWindowID: Tracked] = [:]
    private var apps: [pid_t: AppEntry] = [:]
    private var mru = MRUOrder<CGWindowID>()
    private var appMRU = MRUOrder<pid_t>()
    private var started = false

    var onChange: (() -> Void)?

    init(optionsProvider: @escaping () -> ListOptions) {
        self.optionsProvider = optionsProvider
    }

    // MARK: - 公開 API

    func start() {
        guard !started else { return }
        started = true
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.messagingTimeout)

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.addApp(app, attempt: 0) }
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.removeApp(app.processIdentifier) }
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.appActivated(app.processIdentifier) }
        }
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }

        // 初期 MRU: 画面上の重なり順(前面が先)
        for id in Self.onScreenWindowIDsFrontToBack() { mru.appendIfMissing(id) }

        for app in NSWorkspace.shared.runningApplications { addApp(app, attempt: 0) }
        if let front = NSWorkspace.shared.frontmostApplication { appMRU.touch(front.processIdentifier) }
        updateSpaces()
    }

    func currentList() -> [WindowItem] {
        let ws = mru.sorted(windows.values.map(\.item), id: { $0.windowID ?? 0 })
        let withWindows = Set(windows.values.map(\.item.pid))
        let windowless = apps.values
            .filter { !withWindows.contains($0.app.processIdentifier) }
            .map { e in
                WindowItem(windowID: nil, pid: e.app.processIdentifier,
                           appName: e.app.localizedName ?? "", title: "",
                           isAppHidden: e.app.isHidden)
            }
        return buildList(windows: ws, windowlessApps: appMRU.sorted(windowless, id: \.pid), options: optionsProvider())
    }

    func element(for windowID: CGWindowID) -> AXUIElement? {
        windows[windowID]?.element
    }

    func noteActivated(windowID: CGWindowID?, pid: pid_t) {
        if let windowID { mru.touch(windowID) }
        appMRU.touch(pid)
    }

    /// 別デスクトップのウィンドウなど、外部で見つけた窓を追加する(Task 9 で使用)
    func addDiscovered(_ found: [(CGWindowID, AXUIElement)], pid: pid_t) {
        guard let entry = apps[pid] else { return }
        for (_, el) in found { track(el, entry: entry) }
        updateSpaces()
        onChange?()
    }

    var trackedWindowIDs: Set<CGWindowID> { Set(windows.keys) }
    var trackedPIDs: [pid_t] { Array(apps.keys) }

    // MARK: - アプリ

    private func addApp(_ app: NSRunningApplication, attempt: Int) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != getpid(), !app.isTerminated else { return }
        let entry = apps[pid] ?? AppEntry(app: app, element: AXUIElementCreateApplication(pid))
        apps[pid] = entry
        appMRU.appendIfMissing(pid)

        if entry.observer == nil {
            entry.observer = makeObserver(pid: pid, appElement: entry.element)
            if entry.observer == nil, attempt < 5 {
                // 起動直後は AX が応答しないことがあるので少し待って再試行
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    MainActor.assumeIsolated { self?.addApp(app, attempt: attempt + 1) }
                }
            }
        }
        refreshWindows(of: entry)
        onChange?()
    }

    private func removeApp(_ pid: pid_t) {
        guard let entry = apps.removeValue(forKey: pid) else { return }
        if let obs = entry.observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        }
        for (id, t) in windows where t.item.pid == pid { removeWindow(id) }
        appMRU.remove(pid)
        onChange?()
    }

    private func appActivated(_ pid: pid_t) {
        appMRU.touch(pid)
        guard let entry = apps[pid] else { return }
        refreshWindows(of: entry)
        if let focused = entry.element.element(kAXFocusedWindowAttribute), let id = focused.windowID {
            mru.touch(id)
        }
        pruneDeadWindows()
        onChange?()
    }

    private func spaceChanged() {
        for entry in apps.values { refreshWindows(of: entry) }
        pruneDeadWindows()
        updateSpaces()
        onChange?()
    }

    // MARK: - ウィンドウ

    /// AX が返すウィンドウを追加・更新する。返らなかった窓は消さない(別デスクトップに移っただけの可能性がある)。
    private func refreshWindows(of entry: AppEntry) {
        for el in entry.element.elements(kAXWindowsAttribute) { track(el, entry: entry) }
        let hidden = entry.app.isHidden
        for (id, t) in windows where t.item.pid == entry.app.processIdentifier {
            windows[id]?.item.isAppHidden = hidden
        }
    }

    @discardableResult
    private func track(_ el: AXUIElement, entry: AppEntry) -> CGWindowID? {
        guard let id = el.windowID, Self.isSwitchable(el) else { return nil }
        let item = WindowItem(
            windowID: id,
            pid: entry.app.processIdentifier,
            appName: entry.app.localizedName ?? "",
            title: el.string(kAXTitleAttribute) ?? "",
            isMinimized: el.bool(kAXMinimizedAttribute) ?? false,
            isAppHidden: entry.app.isHidden,
            isOnCurrentSpace: windows[id]?.item.isOnCurrentSpace ?? true,
            isFullscreen: el.bool("AXFullScreen") ?? false
        )
        if windows[id] == nil {
            windows[id] = Tracked(element: el, item: item)
            mru.appendIfMissing(id)
            if let obs = entry.observer { subscribe(obs, el, Self.windowNotifications) }
        } else {
            windows[id]?.item = item
        }
        return id
    }

    private static func isSwitchable(_ el: AXUIElement) -> Bool {
        let subrole = el.string(kAXSubroleAttribute)
        guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { return false }
        guard let s = el.size, s.width >= 50, s.height >= 50 else { return false }
        return true
    }

    private func removeWindow(_ id: CGWindowID) {
        windows.removeValue(forKey: id)
        mru.remove(id)
    }

    private func windowID(matching el: AXUIElement) -> CGWindowID? {
        if let id = el.windowID, windows[id] != nil { return id }
        return windows.first { CFEqual($0.value.element, el) }?.key
    }

    /// CGWindowList に存在しない窓をキャッシュから消す(ID 照合のみ。画面収録権限は不要)
    private func pruneDeadWindows() {
        guard let info = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else { return }
        let alive = Set(info.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value })
        for id in windows.keys where !alive.contains(id) { removeWindow(id) }
    }

    private func updateSpaces() {
        let current = SpaceInfo.currentSpaceIDs()
        guard !current.isEmpty else { return }
        let map = SpaceInfo.spaces(of: Array(windows.keys))
        for (id, spaces) in map where !spaces.isEmpty {
            windows[id]?.item.isOnCurrentSpace = !spaces.isDisjoint(with: current)
        }
    }

    private static func onScreenWindowIDsFrontToBack() -> [CGWindowID] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return info.compactMap { d in
            guard (d[kCGWindowLayer as String] as? Int) == 0 else { return nil }
            return (d[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        }
    }

    // MARK: - AXObserver

    private func makeObserver(pid: pid_t, appElement: AXUIElement) -> AXObserver? {
        var obs: AXObserver?
        guard AXObserverCreate(pid, axCallback, &obs) == .success, let obs else { return nil }
        let ok = subscribe(obs, appElement, Self.appNotifications)
        guard ok else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        return obs
    }

    @discardableResult
    private func subscribe(_ obs: AXObserver, _ el: AXUIElement, _ names: [String]) -> Bool {
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var anyOK = false
        for n in names {
            let r = AXObserverAddNotification(obs, el, n as CFString, refcon)
            if r == .success || r == .notificationAlreadyRegistered { anyOK = true }
            if r == .cannotComplete { break } // 応答しないアプリ: 残りも待たされるだけなので打ち切る
        }
        return anyOK
    }

    fileprivate func handle(_ notification: String, element el: AXUIElement) {
        guard let pid = el.pid, let entry = apps[pid] else { return }
        switch notification {
        case kAXWindowCreatedNotification:
            track(el, entry: entry)
        case kAXFocusedWindowChangedNotification:
            if let id = track(el, entry: entry) ?? windowID(matching: el) { mru.touch(id) }
        case kAXUIElementDestroyedNotification:
            if let id = windowID(matching: el) { removeWindow(id) }
        case kAXTitleChangedNotification:
            if let id = windowID(matching: el) { windows[id]?.item.title = el.string(kAXTitleAttribute) ?? "" }
        case kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification:
            if let id = windowID(matching: el) {
                windows[id]?.item.isMinimized = notification == kAXWindowMiniaturizedNotification
            }
        case kAXApplicationHiddenNotification, kAXApplicationShownNotification:
            let hidden = notification == kAXApplicationHiddenNotification
            for (id, t) in windows where t.item.pid == pid { windows[id]?.item.isAppHidden = hidden }
        case kAXApplicationActivatedNotification:
            appMRU.touch(pid)
        default:
            return
        }
        onChange?()
    }
}

private func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let store = Unmanaged<WindowStore>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String
    MainActor.assumeIsolated { store.handle(name, element: element) }
}
