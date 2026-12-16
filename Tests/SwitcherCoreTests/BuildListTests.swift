import Testing
@testable import SwitcherCore

private func w(_ id: UInt32, cur: Bool = true, min: Bool = false, hid: Bool = false, fs: Bool = false) -> WindowItem {
    WindowItem(windowID: id, pid: 1, appName: "A", title: "t\(id)", isMinimized: min, isAppHidden: hid, isOnCurrentSpace: cur, isFullscreen: fs)
}
private let appOnly = WindowItem(windowID: nil, pid: 9, appName: "Mail", title: "")
private let mixed = [w(1), w(2, min: true), w(3, hid: true), w(4, cur: false)]

@Test func scope1ExcludesMinimizedHiddenOtherSpace() {
    let r = buildList(windows: mixed, windowlessApps: [appOnly], options: .init(scope: .currentSpaceVisible, includeFullscreen: false))
    #expect(r.map(\.windowID) == [1, nil])
}

@Test func scope2IncludesMinimizedHidden() {
    let r = buildList(windows: mixed, windowlessApps: [appOnly], options: .init(scope: .includeMinimizedHidden, includeFullscreen: false))
    #expect(r.map(\.windowID) == [1, 2, 3, nil])
}

@Test func scope3IncludesAll() {
    let r = buildList(windows: mixed, windowlessApps: [appOnly], options: .init(scope: .allSpaces, includeFullscreen: false))
    #expect(r.map(\.windowID) == [1, 2, 3, 4, nil])
}

@Test func fullscreenToggle() {
    let fs = w(5, cur: false, fs: true)
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .includeMinimizedHidden, includeFullscreen: true)).count == 1)
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .includeMinimizedHidden, includeFullscreen: false)).map(\.windowID) == [nil])
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .currentSpaceVisible, includeFullscreen: true)).count == 1)
}

@Test func fullscreenOnCurrentSpaceAlwaysIncluded() {
    let fs = w(6, cur: true, fs: true)
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .currentSpaceVisible, includeFullscreen: false)).count == 1)
}

@Test func windowlessAppsAlwaysAppended() {
    for scope in WindowScope.allCases {
        let r = buildList(windows: [], windowlessApps: [appOnly], options: .init(scope: scope, includeFullscreen: false))
        #expect(r == [appOnly])
    }
}

@Test func statusLabelPriority() {
    #expect(appOnly.statusLabel == "ウィンドウなし")
    #expect(w(1, cur: false, min: true).statusLabel == "最小化")
    #expect(w(1, hid: true).statusLabel == "非表示")
    #expect(w(1, cur: false, fs: true).statusLabel == "フルスクリーン")
    #expect(w(1, cur: false).statusLabel == "別デスクトップ")
    #expect(w(1).statusLabel == nil)
    #expect(!w(1).isDimmed)
    #expect(w(1, min: true).isDimmed)
}

// 範囲内のウィンドウが 1 つもないアプリも、アプリ行で到達できるようにする
@Test func appWithOnlyOutOfScopeWindowsGetsAppRow() {
    let a = WindowItem(windowID: 1, pid: 1, appName: "A", title: "a")
    let b = WindowItem(windowID: 2, pid: 2, appName: "B", title: "b", isMinimized: true)
    let r = buildList(windows: [a, b], windowlessApps: [], options: .init(scope: .currentSpaceVisible, includeFullscreen: false))
    #expect(r.map(\.windowID) == [1, nil])
    #expect(r[1].pid == 2)
    #expect(r[1].statusLabel == "最小化")
}

@Test func outOfScopeAppRowOncePerAppAndHiddenLabel() {
    let b1 = WindowItem(windowID: 2, pid: 2, appName: "B", title: "b1", isAppHidden: true)
    let b2 = WindowItem(windowID: 3, pid: 2, appName: "B", title: "b2", isAppHidden: true)
    let r = buildList(windows: [b1, b2], windowlessApps: [appOnly], options: .init(scope: .currentSpaceVisible, includeFullscreen: false))
    #expect(r.map(\.pid) == [2, 9])
    #expect(r[0].statusLabel == "非表示")
}

@Test func windowlessAppsCanBeExcluded() {
    var o = ListOptions(scope: .includeMinimizedHidden, includeFullscreen: true)
    o.includeWindowless = false
    let r = buildList(windows: [w(1)], windowlessApps: [appOnly], options: o)
    #expect(r.map(\.windowID) == [1])
}

@Test func excludingWindowlessKeepsOutOfScopeAppRows() {
    var o = ListOptions(scope: .currentSpaceVisible, includeFullscreen: false)
    o.includeWindowless = false
    let b = WindowItem(windowID: 2, pid: 2, appName: "B", title: "b", isMinimized: true)
    let r = buildList(windows: [b], windowlessApps: [appOnly], options: o)
    #expect(r.map(\.pid) == [2])
}

// 範囲外のアプリ行は、ウィンドウが全部同じ理由で範囲外ならその理由を表示する
private func outOfScopeLabel(_ windows: [WindowItem]) -> String? {
    let r = buildList(windows: windows, windowlessApps: [], options: .init(scope: .currentSpaceVisible, includeFullscreen: false))
    return r.first { $0.windowID == nil }?.statusLabel
}

@Test func outOfScopeLabelOtherDesktop() {
    let a = WindowItem(windowID: 1, pid: 2, appName: "B", title: "", isOnCurrentSpace: false)
    let b = WindowItem(windowID: 2, pid: 2, appName: "B", title: "", isOnCurrentSpace: false)
    #expect(outOfScopeLabel([a, b]) == "別デスクトップ")
}

@Test func outOfScopeLabelFullscreen() {
    let a = WindowItem(windowID: 1, pid: 2, appName: "B", title: "", isOnCurrentSpace: false, isFullscreen: true)
    #expect(outOfScopeLabel([a]) == "フルスクリーン")
}

@Test func outOfScopeLabelAllMinimized() {
    let a = WindowItem(windowID: 1, pid: 2, appName: "B", title: "", isMinimized: true)
    let b = WindowItem(windowID: 2, pid: 2, appName: "B", title: "", isMinimized: true, isOnCurrentSpace: false)
    #expect(outOfScopeLabel([a, b]) == "最小化")
}

@Test func outOfScopeLabelMixedReasons() {
    let a = WindowItem(windowID: 1, pid: 2, appName: "B", title: "", isMinimized: true)
    let b = WindowItem(windowID: 2, pid: 2, appName: "B", title: "", isOnCurrentSpace: false)
    #expect(outOfScopeLabel([a, b]) == "一覧の範囲外")
}

@Test func outOfScopeAppRowsCanBeExcluded() {
    var o = ListOptions(scope: .currentSpaceVisible, includeFullscreen: false)
    o.includeOutOfScopeApps = false
    let a = WindowItem(windowID: 1, pid: 1, appName: "A", title: "a")
    let b = WindowItem(windowID: 2, pid: 2, appName: "B", title: "b", isMinimized: true)
    let r = buildList(windows: [a, b], windowlessApps: [appOnly], options: o)
    #expect(r.map(\.pid) == [1, 9])
}
