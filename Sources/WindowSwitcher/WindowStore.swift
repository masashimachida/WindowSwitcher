import AppKit
@preconcurrency import ApplicationServices
import SwitcherCore

/// ウィンドウ一覧のキャッシュ。通知で差分更新し、キー押下時は currentList() で描画用の配列を返すだけ。
///
/// 他アプリへの AX 問い合わせは相手の応答待ちで数十〜数百 ms かかることがある。
/// メインスレッドを塞ぐとキー入力が遅れるため、AX 呼び出しはすべて axQueue で行い、
/// メインスレッドでは結果の反映だけを行う。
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
        var subscribing = false
        init(app: NSRunningApplication, element: AXUIElement) {
            self.app = app
            self.element = element
        }
    }

    /// バックグラウンドで読み取ったウィンドウの属性
    private struct Snapshot: @unchecked Sendable {
        let id: CGWindowID
        let element: AXUIElement
        let title: String
        let isMinimized: Bool
        let isFullscreen: Bool
    }

    /// 非 Sendable な値をキューへ渡すための入れ物(AX 型はスレッドをまたいで使っても安全)
    private struct Box<T>: @unchecked Sendable { let value: T }

    /// AX の応答待ちの上限。応答しないアプリで固まらないようにする。
    static let messagingTimeout: Float = 0.1

    nonisolated private static let axQueue = DispatchQueue(label: "local.window-switcher.store", qos: .userInitiated)
    nonisolated private static let scanQueue = DispatchQueue(label: "local.window-switcher.scan", qos: .utility)

    nonisolated private static let appNotifications = [
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXApplicationHiddenNotification,
        kAXApplicationShownNotification,
        kAXApplicationActivatedNotification,
    ]
    nonisolated private static let windowNotifications = [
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
    private var scanScheduled = false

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
        scheduleOtherSpaceScan()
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

    /// 表示中の行がまだ存在するか。アプリ行はアプリが動いていれば存在とみなす。
    func exists(_ item: WindowItem) -> Bool {
        if let id = item.windowID { return windows[id] != nil }
        return apps[item.pid] != nil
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
        let elements = Box(value: found.map(\.1))
        background({ elements.value.compactMap(Self.readWindow) }) { [weak self] snaps in
            guard let self else { return }
            for s in snaps { self.upsert(s, pid: pid) }
            self.updateSpaces()
            self.onChange?()
        }
    }

    var trackedWindowIDs: Set<CGWindowID> { Set(windows.keys) }
    var trackedPIDs: [pid_t] { Array(apps.keys) }

    // MARK: - バックグラウンド実行

    /// work を axQueue で実行し、結果をメインスレッドで apply に渡す
    private func background<T>(_ work: @escaping () -> T, then apply: @escaping @MainActor (T) -> Void) {
        let job = Box(value: work)
        let done = Box(value: apply)
        Self.axQueue.async {
            let result = Box(value: job.value())
            DispatchQueue.main.async {
                MainActor.assumeIsolated { done.value(result.value) }
            }
        }
    }

    // MARK: - アプリ

    private func addApp(_ app: NSRunningApplication, attempt: Int) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != getpid(), !app.isTerminated else { return }
        let entry = apps[pid] ?? AppEntry(app: app, element: AXUIElementCreateApplication(pid))
        apps[pid] = entry
        appMRU.appendIfMissing(pid)
        refreshWindows(of: entry)

        guard entry.observer == nil, !entry.subscribing else { return }
        entry.subscribing = true
        let appElement = Box(value: entry.element)
        let refcon = Box(value: Unmanaged.passUnretained(self).toOpaque())
        background({ Box(value: Self.makeObserver(pid: pid, appElement: appElement.value, refcon: refcon.value)) }) { [weak self] obs in
            guard let self, self.apps[pid] === entry else { return }
            entry.subscribing = false
            if let obs = obs.value {
                entry.observer = obs
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
                // 監視開始前に見つけた窓にも窓単位の通知を張る
                self.subscribeWindows(of: entry)
                self.scheduleOtherSpaceScan()
            } else if attempt < 5 {
                // 起動直後は AX が応答しないことがあるので少し待って再試行
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    MainActor.assumeIsolated { self?.addApp(app, attempt: attempt + 1) }
                }
            }
        }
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
        let appElement = Box(value: entry.element)
        background({ () -> ([Snapshot], CGWindowID?, Set<CGWindowID>?) in
            let snaps = appElement.value.elements(kAXWindowsAttribute).compactMap(Self.readWindow)
            let focused = appElement.value.element(kAXFocusedWindowAttribute)?.windowID
            return (snaps, focused, Self.aliveWindowIDs())
        }) { [weak self] snaps, focused, alive in
            guard let self, self.apps[pid] === entry else { return }
            for s in snaps { self.upsert(s, pid: pid) }
            if let focused, self.windows[focused] != nil { self.mru.touch(focused) }
            if let alive { self.prune(alive: alive) }
            self.updateHidden(pid: pid)
            self.onChange?()
        }
    }

    private func spaceChanged() {
        let targets = Box(value: apps.map { ($0.key, $0.value.element) })
        background({ () -> ([(pid_t, [Snapshot])], Set<CGWindowID>?) in
            let all = targets.value.map { pid, el in (pid, el.elements(kAXWindowsAttribute).compactMap(Self.readWindow)) }
            return (all, Self.aliveWindowIDs())
        }) { [weak self] all, alive in
            guard let self else { return }
            for (pid, snaps) in all where self.apps[pid] != nil {
                for s in snaps { self.upsert(s, pid: pid) }
            }
            if let alive { self.prune(alive: alive) }
            self.updateSpaces()
            self.onChange?()
        }
        scheduleOtherSpaceScan()
    }

    // MARK: - 別デスクトップの窓

    /// 別デスクトップ(フルスクリーン含む)にあって AX で見えない窓を探す。
    /// 要素 ID の総当たりで重いので、専用キューで行い、短時間の連続要求はまとめる。キー押下の経路では呼ばない。
    private func scheduleOtherSpaceScan() {
        guard PrivateAPI.createWithRemoteToken != nil, !scanScheduled else { return }
        scanScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            MainActor.assumeIsolated { self?.scanOtherSpaces() }
        }
    }

    private func scanOtherSpaces() {
        scanScheduled = false
        let tracked = trackedWindowIDs
        let pids = Set(apps.keys)
        Self.scanQueue.async { [weak self] in
            let current = SpaceInfo.currentSpaceIDs()
            guard !current.isEmpty,
                  let info = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else { return }
            var owner: [CGWindowID: pid_t] = [:]
            for d in info {
                guard (d[kCGWindowLayer as String] as? Int) == 0,
                      let id = (d[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                      let pid = (d[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                      pids.contains(pid), !tracked.contains(id) else { continue }
                owner[id] = pid
            }
            var wanted: [pid_t: Set<CGWindowID>] = [:]
            for (id, spaces) in SpaceInfo.spaces(of: Array(owner.keys)) where !spaces.isEmpty && spaces.isDisjoint(with: current) {
                if let pid = owner[id] { wanted[pid, default: []].insert(id) }
            }
            for (pid, ids) in wanted {
                let found = Box(value: RemoteWindowFinder.windows(pid: pid, wanted: ids))
                guard !found.value.isEmpty else { continue }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.addDiscovered(found.value, pid: pid) }
                }
            }
        }
    }

    // MARK: - ウィンドウ

    /// AX が返すウィンドウを追加・更新する。返らなかった窓は消さない(別デスクトップに移っただけの可能性がある)。
    private func refreshWindows(of entry: AppEntry) {
        let pid = entry.app.processIdentifier
        let appElement = Box(value: entry.element)
        background({ appElement.value.elements(kAXWindowsAttribute).compactMap(Self.readWindow) }) { [weak self] snaps in
            guard let self, self.apps[pid] === entry else { return }
            for s in snaps { self.upsert(s, pid: pid) }
            self.updateHidden(pid: pid)
            self.updateSpaces()
            self.onChange?()
        }
    }

    private func upsert(_ s: Snapshot, pid: pid_t) {
        guard let entry = apps[pid] else { return }
        let item = WindowItem(
            windowID: s.id,
            pid: pid,
            appName: entry.app.localizedName ?? "",
            title: s.title,
            isMinimized: s.isMinimized,
            isAppHidden: entry.app.isHidden,
            isOnCurrentSpace: windows[s.id]?.item.isOnCurrentSpace ?? true,
            isFullscreen: s.isFullscreen
        )
        if windows[s.id] == nil {
            windows[s.id] = Tracked(element: s.element, item: item)
            mru.appendIfMissing(s.id)
            if let obs = entry.observer { subscribe(obs, [s.element]) }
        } else {
            windows[s.id]?.item = item
        }
    }

    private func updateHidden(pid: pid_t) {
        guard let hidden = apps[pid]?.app.isHidden else { return }
        for (id, t) in windows where t.item.pid == pid { windows[id]?.item.isAppHidden = hidden }
    }

    private func subscribeWindows(of entry: AppEntry) {
        guard let obs = entry.observer else { return }
        let pid = entry.app.processIdentifier
        subscribe(obs, windows.values.filter { $0.item.pid == pid }.map(\.element))
    }

    /// 窓単位の通知を張る(AX 呼び出しなのでバックグラウンドで)。
    /// すぐ消えるポップアップなどは、通知を張る前に消えていて破棄通知が届かない。CGWindowList には残ることがあり
    /// prune でも消えないので、張った後に要素がまだ有効かを確かめ、無効なら一覧から外す。
    private func subscribe(_ obs: AXObserver, _ elements: [AXUIElement]) {
        let job = Box(value: (obs, elements, Unmanaged.passUnretained(self).toOpaque()))
        background({ () -> [AXUIElement] in
            let (obs, elements, refcon) = job.value
            for el in elements { _ = Self.subscribe(obs, el, Self.windowNotifications, refcon: refcon) }
            return elements.filter(\.isInvalid)
        }) { [weak self] gone in
            guard let self, !gone.isEmpty else { return }
            for el in gone {
                if let id = self.windowID(matching: el) { self.removeWindow(id) }
            }
            self.onChange?()
        }
    }

    private func removeWindow(_ id: CGWindowID) {
        windows.removeValue(forKey: id)
        mru.remove(id)
    }

    /// AX 呼び出しなしで、キャッシュ済みの要素と同一のものを探す
    private func windowID(matching el: AXUIElement) -> CGWindowID? {
        windows.first { CFEqual($0.value.element, el) }?.key
    }

    private func prune(alive: Set<CGWindowID>) {
        for id in windows.keys where !alive.contains(id) { removeWindow(id) }
    }

    private func updateSpaces() {
        let ids = Array(windows.keys)
        background({ (SpaceInfo.currentSpaceIDs(), SpaceInfo.spaces(of: ids)) }) { [weak self] current, map in
            guard let self, !current.isEmpty else { return }
            for (id, spaces) in map where !spaces.isEmpty {
                self.windows[id]?.item.isOnCurrentSpace = !spaces.isDisjoint(with: current)
            }
        }
    }

    // MARK: - バックグラウンドで呼ぶ AX 読み取り

    nonisolated private static func readWindow(_ el: AXUIElement) -> Snapshot? {
        let subrole = el.string(kAXSubroleAttribute)
        guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { return nil }
        guard let s = el.size, s.width >= 50, s.height >= 50 else { return nil }
        guard let id = el.windowID else { return nil }
        return Snapshot(id: id, element: el,
                        title: el.string(kAXTitleAttribute) ?? "",
                        isMinimized: el.bool(kAXMinimizedAttribute) ?? false,
                        isFullscreen: el.bool("AXFullScreen") ?? false)
    }

    /// CGWindowList に存在する窓 ID(ID 照合のみ。画面収録権限は不要)
    nonisolated private static func aliveWindowIDs() -> Set<CGWindowID>? {
        guard let info = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else { return nil }
        return Set(info.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value })
    }

    private static func onScreenWindowIDsFrontToBack() -> [CGWindowID] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return info.compactMap { d in
            guard (d[kCGWindowLayer as String] as? Int) == 0 else { return nil }
            return (d[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        }
    }

    nonisolated private static func makeObserver(pid: pid_t, appElement: AXUIElement, refcon: UnsafeMutableRawPointer) -> AXObserver? {
        var obs: AXObserver?
        guard AXObserverCreate(pid, axCallback, &obs) == .success, let obs else { return nil }
        return subscribe(obs, appElement, appNotifications, refcon: refcon) ? obs : nil
    }

    nonisolated private static func subscribe(_ obs: AXObserver, _ el: AXUIElement, _ names: [String], refcon: UnsafeMutableRawPointer) -> Bool {
        var anyOK = false
        for n in names {
            let r = AXObserverAddNotification(obs, el, n as CFString, refcon)
            if r == .success || r == .notificationAlreadyRegistered { anyOK = true }
            if r == .cannotComplete { break } // 応答しないアプリ: 残りも待たされるだけなので打ち切る
        }
        return anyOK
    }

    // MARK: - AX 通知(メインスレッド。ここでは AX 呼び出しをしない)

    fileprivate func handle(_ notification: String, element el: AXUIElement) {
        switch notification {
        case kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification:
            let focus = notification == kAXFocusedWindowChangedNotification
            let box = Box(value: el)
            background({ () -> (pid_t?, Snapshot?) in (box.value.pid, Self.readWindow(box.value)) }) { [weak self] pid, snap in
                guard let self, let pid, let snap else { return }
                self.upsert(snap, pid: pid)
                if focus { self.mru.touch(snap.id) }
                self.onChange?()
            }
        case kAXUIElementDestroyedNotification:
            if let id = windowID(matching: el) { removeWindow(id) }
        case kAXTitleChangedNotification:
            guard let id = windowID(matching: el) else { return }
            let box = Box(value: el)
            background({ box.value.string(kAXTitleAttribute) }) { [weak self] title in
                if let title { self?.windows[id]?.item.title = title }
            }
        case kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification:
            if let id = windowID(matching: el) {
                windows[id]?.item.isMinimized = notification == kAXWindowMiniaturizedNotification
            }
        case kAXApplicationHiddenNotification, kAXApplicationShownNotification:
            let hidden = notification == kAXApplicationHiddenNotification
            // AXUIElementGetPid はプロセス内で完結する(相手アプリへの問い合わせなし)
            guard let pid = el.pid else { return }
            for (id, t) in windows where t.item.pid == pid { windows[id]?.item.isAppHidden = hidden }
        case kAXApplicationActivatedNotification:
            if let pid = el.pid { appMRU.touch(pid) }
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
