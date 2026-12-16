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
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .includeMinimizedHidden, includeFullscreen: false)).isEmpty)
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
