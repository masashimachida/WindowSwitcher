/// 一覧の 1 行。windowID が nil の行は「ウィンドウなしアプリ」。
public struct WindowItem: Equatable, Sendable {
    public var windowID: UInt32?
    public var pid: Int32
    public var appName: String
    public var title: String
    public var isMinimized: Bool
    public var isAppHidden: Bool
    public var isOnCurrentSpace: Bool
    public var isFullscreen: Bool
    /// アプリ行(windowID == nil)のうち、ウィンドウはあるが全部が一覧の範囲外のもの
    public var hasOutOfScopeWindows: Bool

    public init(windowID: UInt32?, pid: Int32, appName: String, title: String,
                isMinimized: Bool = false, isAppHidden: Bool = false,
                isOnCurrentSpace: Bool = true, isFullscreen: Bool = false, hasOutOfScopeWindows: Bool = false) {
        self.windowID = windowID
        self.pid = pid
        self.appName = appName
        self.title = title
        self.isMinimized = isMinimized
        self.isAppHidden = isAppHidden
        self.isOnCurrentSpace = isOnCurrentSpace
        self.isFullscreen = isFullscreen
        self.hasOutOfScopeWindows = hasOutOfScopeWindows
    }

    public var statusLabel: String? {
        if windowID == nil {
            if !hasOutOfScopeWindows { return "ウィンドウなし" }
            // 範囲外のアプリ行: 下の窓と同じ理由で表示し、理由が混ざっていれば「一覧の範囲外」
            return windowStatus ?? "一覧の範囲外"
        }
        return windowStatus
    }

    private var windowStatus: String? {
        if isAppHidden { return "非表示" }
        if isMinimized { return "最小化" }
        if isFullscreen && !isOnCurrentSpace { return "フルスクリーン" }
        if !isOnCurrentSpace { return "別デスクトップ" }
        return nil
    }

    public var isDimmed: Bool { statusLabel != nil }
}

public enum WindowScope: String, Codable, CaseIterable, Sendable {
    case currentSpaceVisible
    case includeMinimizedHidden
    case allSpaces
}

public struct ListOptions: Equatable, Sendable {
    public var scope: WindowScope
    public var includeFullscreen: Bool
    /// ウィンドウを 1 つも持たないアプリの行を出すか
    public var includeWindowless: Bool
    /// ウィンドウはあるが全部が範囲外のアプリを、アプリ行として出すか
    public var includeOutOfScopeApps: Bool

    public init(scope: WindowScope, includeFullscreen: Bool, includeWindowless: Bool = true, includeOutOfScopeApps: Bool = true) {
        self.includeOutOfScopeApps = includeOutOfScopeApps
        self.scope = scope
        self.includeFullscreen = includeFullscreen
        self.includeWindowless = includeWindowless
    }
}

/// windows は MRU 順で渡す。範囲でフィルタし、その後に
/// 「ウィンドウはあるが全部が範囲外のアプリ」のアプリ行、最後にウィンドウなしアプリを並べる。
/// 標準の cmd+tab を止めても、どのアプリにもキーボードで到達できるようにするため。
public func buildList(windows: [WindowItem], windowlessApps: [WindowItem], options: ListOptions) -> [WindowItem] {
    let shown = windows.filter { isIncluded($0, options) }
    let shownPIDs = Set(shown.map(\.pid))
    var seen = Set<Int32>()
    var appRows: [WindowItem] = []
    for w in windows where options.includeOutOfScopeApps && !shownPIDs.contains(w.pid) && seen.insert(w.pid).inserted {
        // アプリ行の状態は、そのアプリの全ウィンドウが同じ理由で範囲外のときだけ立てる
        let mine = windows.filter { $0.pid == w.pid }
        appRows.append(WindowItem(windowID: nil, pid: w.pid, appName: w.appName, title: "",
                                  isMinimized: mine.allSatisfy(\.isMinimized),
                                  isAppHidden: w.isAppHidden,
                                  isOnCurrentSpace: mine.contains { $0.isOnCurrentSpace },
                                  isFullscreen: mine.allSatisfy(\.isFullscreen),
                                  hasOutOfScopeWindows: true))
    }
    return shown + appRows + (options.includeWindowless ? windowlessApps : [])
}

private func isIncluded(_ w: WindowItem, _ o: ListOptions) -> Bool {
    if o.scope == .allSpaces { return true }
    if w.isFullscreen && !w.isOnCurrentSpace { return o.includeFullscreen }
    switch o.scope {
    case .currentSpaceVisible: return w.isOnCurrentSpace && !w.isMinimized && !w.isAppHidden
    case .includeMinimizedHidden: return w.isOnCurrentSpace || w.isMinimized || w.isAppHidden
    case .allSpaces: return true
    }
}

/// 表示中の一覧から、なくなった行だけを除く(並び順は変えない)。
/// 選択は同じ行を追い、選択行が消えたら次の行、次がなければ末尾にする。
public func removingGone(_ items: [WindowItem], selected: Int, exists: (WindowItem) -> Bool) -> (items: [WindowItem], selected: Int) {
    let alive = items.map(exists)
    let remaining = zip(items, alive).filter(\.1).map(\.0)
    let before = alive.prefix(max(selected, 0)).filter { $0 }.count
    return (remaining, max(0, min(before, remaining.count - 1)))
}
