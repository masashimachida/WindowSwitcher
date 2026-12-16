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

    public init(windowID: UInt32?, pid: Int32, appName: String, title: String,
                isMinimized: Bool = false, isAppHidden: Bool = false,
                isOnCurrentSpace: Bool = true, isFullscreen: Bool = false) {
        self.windowID = windowID
        self.pid = pid
        self.appName = appName
        self.title = title
        self.isMinimized = isMinimized
        self.isAppHidden = isAppHidden
        self.isOnCurrentSpace = isOnCurrentSpace
        self.isFullscreen = isFullscreen
    }

    public var statusLabel: String? {
        if windowID == nil { return "ウィンドウなし" }
        if isMinimized { return "最小化" }
        if isAppHidden { return "非表示" }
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

    public init(scope: WindowScope, includeFullscreen: Bool) {
        self.scope = scope
        self.includeFullscreen = includeFullscreen
    }
}

/// windows は MRU 順で渡す。範囲でフィルタし、末尾にウィンドウなしアプリを連結する。
public func buildList(windows: [WindowItem], windowlessApps: [WindowItem], options: ListOptions) -> [WindowItem] {
    windows.filter { isIncluded($0, options) } + windowlessApps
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
