# Window Switcher Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** cmd+tab(変更可)でウィンドウ単位に切り替える、サムネイルなしの軽量メニューバー常駐アプリを作る。

**Architecture:**
純粋ロジック(ショートカット判定、状態機械、MRU、一覧フィルタ)は `SwitcherCore` ライブラリに置き、Swift Testing で単体テストする。
OS との接点(Carbon ホットキー + CGEventTap、AX によるウィンドウ監視、SkyLight による前面化、NSPanel)は実行ターゲット `WindowSwitcher` に置く。
ウィンドウ一覧は通知で常時キャッシュし、キー押下時は描画だけを行う。

**Tech Stack:** Swift 6.4 ツールチェーン(言語モード 5)、Swift Package Manager、AppKit、SwiftUI(設定画面のみ)、Carbon HIToolbox、ApplicationServices(AX)、SkyLight/CGS 非公開 API(`dlsym` で解決)、Swift Testing、make。

**Spec:** `docs/superpowers/specs/2026-12-17-window-switcher-design.md`

## Global Constraints

- 最小デプロイ対象 macOS 14。開発機は macOS 26 / arm64
- 外部依存ライブラリなし
- 必要な権限はアクセシビリティのみ。画面収録権限を要求するコード(`CGWindowListCreateImage`、ScreenCaptureKit、`kCGWindowName` の利用)を入れない
- サムネイルを扱わない
- Xcode プロジェクトを作らない。ビルドは `make` / `swift build` で完結
- 非公開 API はすべて `Sources/WindowSwitcher/PrivateAPI.swift` に集約し、`dlsym` で解決する。解決できなければ公開 API にフォールバックする(クラッシュしない)
- パネル表示目標 16ms 以内、前面化目標 50ms 以内
- キー押下の処理経路でウィンドウを列挙し直さない
- バンドル ID は `local.window-switcher`(個人情報を含めない)
- UI 文言は日本語
- このディレクトリはまだ git リポジトリではない。Task 1 で `git init` し、各タスクの終わりにコミットする

## Review Focus

1. **アプリが落ちた・kill された後に標準の cmd+tab が無効のまま残る** → 起動時に必ず一度復元してから無効化し直す。SIGTERM / SIGINT でも復元する(Task 7 の手動ステップで確認)
2. **応答しないアプリ(レインボーカーソル中)があるとパネルが固まる** → AX の既定タイムアウトは約 6 秒。アプリ要素ごとに `AXUIElementSetMessagingTimeout(…, 0.1)` を設定する(Task 4 で実装、手動ステップで確認)
3. **パネル表示後、確定前に選択中のウィンドウが閉じられる** → クラッシュせず、そのアプリの前面化にフォールバックする(Task 5 のテストと手動ステップ)
4. **ウィンドウ数が画面に収まらない** → 選択行が常に見える位置にスクロールされる(Task 6 の手動ステップ)
5. **ショートカット記録中に現在のショートカットが発火する** → 記録中は HotkeyController を一時停止する(Task 8 の手動ステップ)

---

## ファイル構成

```
Package.swift
Makefile
Resources/Info.plist
scripts/make-cert.sh
Sources/SwitcherCore/
  Shortcut.swift          # ModifierSet, Shortcut, 表示文字列, 妥当性
  KeyClassifier.swift     # KeyInput, classify(), isModifierReleased()
  SwitchStateMachine.swift# SwitchAction, SwitchStateMachine
  InputDeduper.swift      # Carbon と EventTap の二重入力排除
  WindowItem.swift        # WindowItem, WindowScope, ListOptions, buildList()
  MRUOrder.swift          # MRUOrder<ID>
Sources/WindowSwitcher/
  main.swift              # NSApplication 起動 + デバッグ用 CLI フラグ
  AppDelegate.swift       # 配線、ステータスメニュー、権限待ち
  PrivateAPI.swift        # dlsym で解決する非公開 API
  AX.swift                # AXUIElement の薄いラッパー
  SpaceInfo.swift         # CGS によるデスクトップ情報
  WindowStore.swift       # ウィンドウキャッシュ、AXObserver、MRU
  RemoteWindowFinder.swift# 別デスクトップのウィンドウ取得(Task 9)
  WindowActivator.swift   # 前面化
  IconCache.swift
  SwitcherPanel.swift     # NSPanel + 行ビュー
  HotkeyController.swift  # Carbon ホットキー + EventTap + 修飾キーポーリング
  NativeSwitcher.swift    # 標準 cmd+tab の無効化・復元
  Settings.swift          # UserDefaults 永続化
  SettingsView.swift      # SwiftUI 設定画面 + ShortcutRecorder
  Perf.swift              # 計測ログ
Tests/SwitcherCoreTests/
  ShortcutTests.swift, KeyClassifierTests.swift, SwitchStateMachineTests.swift,
  InputDeduperTests.swift, MRUOrderTests.swift, BuildListTests.swift
```

---

### Task 1: パッケージ雛形、ビルド、署名、Shortcut モデル

**Files:**
- Create: `Package.swift`, `Makefile`, `Resources/Info.plist`, `scripts/make-cert.sh`, `.gitignore`
- Create: `Sources/SwitcherCore/Shortcut.swift`
- Create: `Sources/WindowSwitcher/main.swift`, `Sources/WindowSwitcher/AppDelegate.swift`
- Test: `Tests/SwitcherCoreTests/ShortcutTests.swift`

**Interfaces:**
- Produces:
  - `public struct ModifierSet: OptionSet, Codable, Hashable, Sendable { rawValue: UInt8 }`。値は `.command = 1`, `.option = 2`, `.control = 4`, `.shift = 8`
  - `ModifierSet.init(cgFlags: CGEventFlags)`(`.maskCommand/.maskAlternate/.maskControl/.maskShift` から変換)
  - `ModifierSet.carbonFlags: UInt32`(`cmdKey 0x100`, `shiftKey 0x200`, `optionKey 0x800`, `controlKey 0x1000`)
  - `public struct Shortcut: Codable, Equatable, Sendable { var keyCode: UInt16; var modifiers: ModifierSet; var keyLabel: String }`
  - `Shortcut.commandTab = Shortcut(keyCode: 48, modifiers: [.command], keyLabel: "⇥")`
  - `Shortcut.isValid: Bool` — 修飾キー 1 つ以上、かつ keyCode が 53(esc)、125(↓)、126(↑)以外
  - `Shortcut.displayString: String` — 記号を `⌃⌥⇧⌘` の順に並べ、keyLabel を続ける
  - `make build | test | app | install | run | cert | clean`

- [ ] **Step 1: `git init`、`.gitignore`(`.build/`, `build/`)を作る**

- [ ] **Step 2: `Package.swift` を作る**
  - `swift-tools-version: 6.0`、`platforms: [.macOS(.v14)]`
  - ターゲット: library `SwitcherCore`、executableTarget `WindowSwitcher`(依存: SwitcherCore)、testTarget `SwitcherCoreTests`
  - 全ターゲットに `swiftSettings: [.swiftLanguageMode(.v5)]`。C コールバックと Swift 6 の厳格な並行性チェックの摩擦を避けるため

- [ ] **Step 3: 失敗するテストを書く**

```swift
import Testing
import CoreGraphics
@testable import SwitcherCore

@Test func commandTabDefault() {
    #expect(Shortcut.commandTab.keyCode == 48)
    #expect(Shortcut.commandTab.modifiers == [.command])
    #expect(Shortcut.commandTab.displayString == "⌘⇥")
}
@Test func displayOrder() {
    let s = Shortcut(keyCode: 50, modifiers: [.command, .shift, .control, .option], keyLabel: "`")
    #expect(s.displayString == "⌃⌥⇧⌘`")
}
@Test func validity() {
    #expect(Shortcut.commandTab.isValid)
    #expect(!Shortcut(keyCode: 48, modifiers: [], keyLabel: "⇥").isValid)
    #expect(!Shortcut(keyCode: 53, modifiers: [.command], keyLabel: "esc").isValid)
    #expect(!Shortcut(keyCode: 126, modifiers: [.option], keyLabel: "↑").isValid)
}
@Test func fromCGFlags() {
    #expect(ModifierSet(cgFlags: [.maskCommand, .maskShift, .maskAlphaShift]) == [.command, .shift])
}
@Test func carbonFlags() {
    #expect(ModifierSet([.command, .shift]).carbonFlags == 0x300)
    #expect(ModifierSet([.option, .control]).carbonFlags == 0x1800)
}
@Test func codableRoundTrip() throws {
    let data = try JSONEncoder().encode(Shortcut.commandTab)
    #expect(try JSONDecoder().decode(Shortcut.self, from: data) == .commandTab)
}
```

- [ ] **Step 4: `swift test` を実行して失敗を確認**(期待: コンパイルエラー `cannot find 'Shortcut'`)

- [ ] **Step 5: `Shortcut.swift` を実装**

- [ ] **Step 6: `swift test` 全パスを確認**

- [ ] **Step 7: 最小のアプリ本体**
  - `main.swift`: `NSApplication.shared` に `AppDelegate` を設定して `run()`
  - `AppDelegate`: `NSStatusItem`(SF Symbol `rectangle.stack`)。メニューは「終了」のみ。`NSApp.setActivationPolicy(.accessory)`

- [ ] **Step 8: `Resources/Info.plist`**
  - `CFBundleIdentifier=local.window-switcher`
  - `CFBundleName=WindowSwitcher`、`CFBundleExecutable=WindowSwitcher`
  - `CFBundlePackageType=APPL`、`LSUIElement=true`、`LSMinimumSystemVersion=14.0`
  - `CFBundleShortVersionString=0.1`、`CFBundleVersion=1`

- [ ] **Step 9: `scripts/make-cert.sh`**
  - ログインキーチェーンに自己署名のコード署名証明書 `WindowSwitcher Local Signing` を作る
  - 中身: `openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=WindowSwitcher Local Signing" -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=critical,codeSigning"` → `openssl pkcs12 -export` → `security import … -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign`
  - 既に存在すれば何もしない(`security find-certificate -c` で判定)
  - 一時ファイルは `mktemp -d` に置き、終了時に削除する

- [ ] **Step 10: `Makefile`**
  - `build`: `swift build -c release`
  - `test`: `swift test`
  - `app`: build → `build/WindowSwitcher.app/Contents/{MacOS,Resources}` を組み立て、Info.plist をコピー → `codesign --force -s "$(SIGN_ID)" build/WindowSwitcher.app`
    - `SIGN_ID` は、`security find-certificate -c "WindowSwitcher Local Signing"` が成功すればその名前、失敗すれば `-`(ad-hoc)。ad-hoc 時は「ビルドごとにアクセシビリティ許可が外れます。make cert を実行してください」と警告を出す
  - `install`: app → 起動中なら `pkill -x WindowSwitcher` → `~/Applications/` へ `ditto` → `open`
  - `run`: app → `open build/WindowSwitcher.app`
  - `cert`: `scripts/make-cert.sh`
  - `clean`

- [ ] **Step 11: 検証**
  - `make app && open build/WindowSwitcher.app`
  - 期待: メニューバーにアイコンが出て、Dock には出ない。「終了」で終わる
  - `make cert` はキーチェーンの確認ダイアログが出るため、**ユーザーに実行を依頼する**(実装者は実行しない)

- [ ] **Step 12: コミット** `feat: scaffold package, app bundle build, Shortcut model`

---

### Task 2: キー判定・状態機械・二重入力排除

**Files:**
- Create: `Sources/SwitcherCore/KeyClassifier.swift`, `SwitchStateMachine.swift`, `InputDeduper.swift`
- Test: `Tests/SwitcherCoreTests/KeyClassifierTests.swift`, `SwitchStateMachineTests.swift`, `InputDeduperTests.swift`

**Interfaces:**
- Consumes: `Shortcut`, `ModifierSet`
- Produces:
  - `public enum KeyInput: Equatable, Hashable, Sendable { case trigger(shift: Bool), up, down, escape, modifiersReleased, other, click(index: Int) }`
  - `public func classify(keyCode: UInt16, modifiers: ModifierSet, shortcut: Shortcut, isActive: Bool) -> KeyInput?`
    - nil は「関係ないので素通し」の意味
  - `public func isModifierReleased(current: ModifierSet, shortcut: Shortcut) -> Bool`
  - `public enum SwitchAction: Equatable, Sendable { case none, show(selected: Int), move(selected: Int), commit(index: Int), cancel }`
  - `public struct SwitchStateMachine { public private(set) var isActive: Bool; public private(set) var selected: Int; public init(); public mutating func handle(_ input: KeyInput, itemCount: Int) -> SwitchAction }`
  - `public struct InputDeduper { public init(window: Duration = .milliseconds(50)); public mutating func accept(_ input: KeyInput, from source: InputSource, at time: ContinuousClock.Instant, isRepeat: Bool) -> Bool }`
  - `public enum InputSource: Sendable { case tap, carbon }`

**規則(テストで固定する):**
- `classify`(非アクティブ時)
  - `modifiers == shortcut.modifiers` かつ keyCode 一致 → `.trigger(shift: false)`
  - ショートカットが shift を含まず、`modifiers == shortcut.modifiers ∪ .shift` かつ keyCode 一致 → `.trigger(shift: true)`
  - それ以外 → nil
- `classify`(アクティブ時)
  - keyCode 一致 → `.trigger(shift: !shortcut.modifiers.contains(.shift) && modifiers.contains(.shift))`
  - 126 → `.up`、125 → `.down`、53 → `.escape`、それ以外 → `.other`
- `isModifierReleased`: `current ∩ shortcut.modifiers` が空なら true(設定の修飾キーがすべて離れた)
- 状態機械
  - 非アクティブで `.trigger(false)` → 項目 2 個以上なら selected=1、1 個なら 0。`.show`
  - 非アクティブで `.trigger(true)` → selected = itemCount-1。`.show`
  - itemCount==0、または非アクティブでそれ以外の入力 → `.none`(アクティブにならない)
  - アクティブで `.trigger(false)` / `.down` → 次へ(循環)。`.trigger(true)` / `.up` → 前へ(循環)
  - `.escape` → `.cancel`。`.modifiersReleased` → `.commit(selected)`。`.click(i)` → `.commit(i)`。いずれも非アクティブに戻る
  - `.other` → `.none`(アクティブのまま)
- 二重排除: Carbon と EventTap の両方から同じキーが届きうる。片方の非リピート入力から 50ms 以内に、もう片方から同じ入力が来たら 1 回だけ捨てる(1 対 1 で対応付け、使った記録は消す)。`isRepeat == true` の入力は常に受け付け、記録もしない

- [ ] **Step 1: 失敗するテストを書く**(上の規則を 1 規則 1 テストで書く。代表例:)

```swift
@Test func firstTriggerSelectsSecond() {
    var sm = SwitchStateMachine()
    #expect(sm.handle(.trigger(shift: false), itemCount: 3) == .show(selected: 1))
    #expect(sm.isActive)
}
@Test func singleItemSelectsFirst() {
    var sm = SwitchStateMachine()
    #expect(sm.handle(.trigger(shift: false), itemCount: 1) == .show(selected: 0))
}
@Test func emptyListDoesNotActivate() {
    var sm = SwitchStateMachine()
    #expect(sm.handle(.trigger(shift: false), itemCount: 0) == .none)
    #expect(!sm.isActive)
}
@Test func wrapsForwardAndBackward() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)        // 1
    #expect(sm.handle(.down, itemCount: 3) == .move(selected: 2))
    #expect(sm.handle(.trigger(shift: false), itemCount: 3) == .move(selected: 0))
    #expect(sm.handle(.trigger(shift: true), itemCount: 3) == .move(selected: 2))
}
@Test func releaseCommits() {
    var sm = SwitchStateMachine()
    _ = sm.handle(.trigger(shift: false), itemCount: 3)
    #expect(sm.handle(.modifiersReleased, itemCount: 3) == .commit(index: 1))
    #expect(!sm.isActive)
}
@Test func escapeCancels() { /* .cancel かつ !isActive */ }
@Test func clickCommitsIndex() { /* .click(index: 2) → .commit(index: 2) */ }
@Test func otherKeyIsSwallowedWhileActive() { /* .other → .none かつ isActive */ }

@Test func classifyInactive() {
    let s = Shortcut.commandTab
    #expect(classify(keyCode: 48, modifiers: [.command], shortcut: s, isActive: false) == .trigger(shift: false))
    #expect(classify(keyCode: 48, modifiers: [.command, .shift], shortcut: s, isActive: false) == .trigger(shift: true))
    #expect(classify(keyCode: 48, modifiers: [.command, .option], shortcut: s, isActive: false) == nil)
    #expect(classify(keyCode: 0, modifiers: [.command], shortcut: s, isActive: false) == nil)
}
@Test func classifyActive() {
    let s = Shortcut.commandTab
    #expect(classify(keyCode: 126, modifiers: [.command], shortcut: s, isActive: true) == .up)
    #expect(classify(keyCode: 125, modifiers: [.command], shortcut: s, isActive: true) == .down)
    #expect(classify(keyCode: 53, modifiers: [.command], shortcut: s, isActive: true) == .escape)
    #expect(classify(keyCode: 0, modifiers: [.command], shortcut: s, isActive: true) == .other)
}
@Test func shortcutWithShiftNeverReverses() {
    let s = Shortcut(keyCode: 48, modifiers: [.command, .shift], keyLabel: "⇥")
    #expect(classify(keyCode: 48, modifiers: [.command, .shift], shortcut: s, isActive: true) == .trigger(shift: false))
}
@Test func releaseDetection() {
    #expect(isModifierReleased(current: [], shortcut: .commandTab))
    #expect(isModifierReleased(current: [.shift], shortcut: .commandTab))
    #expect(!isModifierReleased(current: [.command], shortcut: .commandTab))
    let s = Shortcut(keyCode: 48, modifiers: [.command, .option], keyLabel: "⇥")
    #expect(!isModifierReleased(current: [.option], shortcut: s))
}

@Test func dedupeDropsMatchingCounterpart() {
    var d = InputDeduper(); let t0 = ContinuousClock.now
    #expect(d.accept(.down, from: .tap, at: t0, isRepeat: false))
    #expect(!d.accept(.down, from: .carbon, at: t0 + .milliseconds(10), isRepeat: false))
    #expect(d.accept(.down, from: .carbon, at: t0 + .milliseconds(20), isRepeat: false)) // 対応済みなので次は通す
}
@Test func dedupeExpires() { /* 60ms 後の対向入力は通る */ }
@Test func repeatsAlwaysPass() { /* isRepeat=true は記録も排除もしない */ }
@Test func sameSourceNeverDeduped() { /* tap→tap は両方通る */ }
```

- [ ] **Step 2: `swift test` で失敗を確認**
- [ ] **Step 3: 3 ファイルを実装**
- [ ] **Step 4: `swift test` 全パスを確認**
- [ ] **Step 5: コミット** `feat: key classification, switch state machine, input deduper`

---

### Task 3: ウィンドウ項目・MRU・一覧の組み立て

**Files:**
- Create: `Sources/SwitcherCore/WindowItem.swift`, `Sources/SwitcherCore/MRUOrder.swift`
- Test: `Tests/SwitcherCoreTests/MRUOrderTests.swift`, `BuildListTests.swift`

**Interfaces:**
- Produces:
  - `public struct WindowItem: Equatable, Sendable { var windowID: UInt32?; var pid: Int32; var appName: String; var title: String; var isMinimized: Bool; var isAppHidden: Bool; var isOnCurrentSpace: Bool; var isFullscreen: Bool }`
    - `windowID == nil` はウィンドウなしアプリの行
    - 全フィールドを引数に取る memberwise の public init を用意する(既定値: Bool は false、isOnCurrentSpace は true)
  - `WindowItem.statusLabel: String?` — 優先順に「ウィンドウなし」「最小化」「非表示」「フルスクリーン」「別デスクトップ」(isOnCurrentSpace==false のとき)、該当なしは nil
  - `WindowItem.isDimmed: Bool` — `statusLabel != nil`
  - `public enum WindowScope: String, Codable, CaseIterable, Sendable { case currentSpaceVisible, includeMinimizedHidden, allSpaces }`
  - `public struct ListOptions: Equatable, Sendable { var scope: WindowScope; var includeFullscreen: Bool }`
  - `public func buildList(windows: [WindowItem], windowlessApps: [WindowItem], options: ListOptions) -> [WindowItem]`
  - `public struct MRUOrder<ID: Hashable> { public private(set) var ids: [ID]; init(); mutating func touch(_:); mutating func appendIfMissing(_:); mutating func remove(_:); func sorted<T>(_ items: [T], id: (T) -> ID) -> [T] }`

**規則:**
- `buildList` は `windows`(MRU 順で渡される)をフィルタし、末尾に `windowlessApps` をそのまま連結する(全範囲で常に含める)
- ウィンドウの採否
  - `allSpaces`: 常に採用
  - フルスクリーンかつ現在のデスクトップにない: `includeFullscreen` のときだけ採用(範囲 1・2)
  - `currentSpaceVisible`: `isOnCurrentSpace && !isMinimized && !isAppHidden`
  - `includeMinimizedHidden`: `isOnCurrentSpace || isMinimized || isAppHidden`
- `MRUOrder`
  - `touch` は先頭へ移動(なければ先頭に挿入)
  - `appendIfMissing` は末尾に追加
  - `sorted` は ids 順に並べる。ids にない要素は末尾に、入力順を保って並べる

- [ ] **Step 1: 失敗するテストを書く**(各規則 1 テスト。代表例:)

```swift
func w(_ id: UInt32, cur: Bool = true, min: Bool = false, hid: Bool = false, fs: Bool = false) -> WindowItem {
    WindowItem(windowID: id, pid: 1, appName: "A", title: "t\(id)", isMinimized: min, isAppHidden: hid, isOnCurrentSpace: cur, isFullscreen: fs)
}
let appOnly = WindowItem(windowID: nil, pid: 9, appName: "Mail", title: "")

@Test func scope1ExcludesMinimizedHiddenOtherSpace() {
    let r = buildList(windows: [w(1), w(2, min: true), w(3, hid: true), w(4, cur: false)],
                      windowlessApps: [appOnly], options: .init(scope: .currentSpaceVisible, includeFullscreen: false))
    #expect(r.map(\.windowID) == [1, nil])
}
@Test func scope2IncludesMinimizedHidden() { /* → [1,2,3,nil] */ }
@Test func scope3IncludesAll() { /* → [1,2,3,4,nil] */ }
@Test func fullscreenToggle() {
    let fs = w(5, cur: false, fs: true)
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .includeMinimizedHidden, includeFullscreen: true)).count == 1)
    #expect(buildList(windows: [fs], windowlessApps: [], options: .init(scope: .includeMinimizedHidden, includeFullscreen: false)).isEmpty)
}
@Test func statusLabelPriority() {
    #expect(appOnly.statusLabel == "ウィンドウなし")
    #expect(w(1, cur: false, min: true).statusLabel == "最小化")
    #expect(w(1, cur: false, fs: true).statusLabel == "フルスクリーン")
    #expect(w(1, cur: false).statusLabel == "別デスクトップ")
    #expect(w(1).statusLabel == nil)
}
@Test func mruTouchMovesToFront() {
    var m = MRUOrder<Int>(); m.appendIfMissing(1); m.appendIfMissing(2); m.touch(2)
    #expect(m.ids == [2, 1])
}
@Test func mruSortedPutsUnknownLastInInputOrder() {
    var m = MRUOrder<Int>(); m.touch(3)
    #expect(m.sorted([1, 3, 2], id: { $0 }) == [3, 1, 2])
}
@Test func mruRemove() { /* remove 後 ids に含まれない */ }
```

- [ ] **Step 2: 失敗を確認** → **Step 3: 実装** → **Step 4: 全パス確認**
- [ ] **Step 5: コミット** `feat: window item model, MRU order, list filtering`

---

### Task 4: 非公開 API、AX ラッパー、WindowStore(現在のデスクトップ)

**Files:**
- Create: `Sources/WindowSwitcher/PrivateAPI.swift`, `AX.swift`, `SpaceInfo.swift`, `WindowStore.swift`
- Modify: `Sources/WindowSwitcher/main.swift`(`--dump-windows` を追加)

**Interfaces:**
- Consumes: `WindowItem`, `MRUOrder`, `ListOptions`, `buildList`
- Produces:
  - `enum PrivateAPI`(すべて Optional の関数ポインタ。`dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)` と `dlsym(RTLD_DEFAULT, …)` で解決)
    - `getWindow: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)?` ← `_AXUIElementGetWindow`
    - `mainConnection: (@convention(c) () -> Int32)?` ← `CGSMainConnectionID`
    - `copyManagedDisplaySpaces: (@convention(c) (Int32) -> Unmanaged<CFArray>?)?` ← `CGSCopyManagedDisplaySpaces`
    - `copySpacesForWindows: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?)?` ← `CGSCopySpacesForWindows`(mask は 7 = 全種)
    - `setSymbolicHotKeyEnabled: (@convention(c) (Int32, Bool) -> CGError)?` ← `CGSSetSymbolicHotKeyEnabled`
    - `isSymbolicHotKeyEnabled: (@convention(c) (Int32) -> Bool)?` ← `CGSIsSymbolicHotKeyEnabled`
    - `setFrontProcess: (@convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError)?` ← `_SLPSSetFrontProcessWithOptions`
    - `postEventRecordTo: (@convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError)?` ← `SLPSPostEventRecordTo`
    - `getProcessForPID: (@convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus)?` ← `GetProcessForPID`(Swift から直接は使えないため)
    - `createWithRemoteToken: (@convention(c) (CFData) -> Unmanaged<AXUIElement>?)?` ← `_AXUIElementCreateWithRemoteToken`(Task 10 で使用)
  - `extension AXUIElement { func attr<T>(_ name: String) -> T?; func set(_ name: String, _ value: CFTypeRef) -> Bool; var windowID: CGWindowID? }`
  - `enum SpaceInfo { static func currentSpaceIDs() -> Set<UInt64>; static func fullscreenSpaceIDs() -> Set<UInt64>; static func spaces(of windowIDs: [CGWindowID]) -> [CGWindowID: Set<UInt64>] }`
    - `CGSCopyManagedDisplaySpaces` の各ディスプレイ辞書から取る。`"Current Space"."id64"` が表示中のデスクトップ、`"Spaces"[].type == 4` がフルスクリーン。窓ごとの所属は `CGSCopySpacesForWindows` を 1 窓ずつ呼んで得る
    - API が無ければ、`currentSpaceIDs` は空、`spaces(of:)` は空辞書を返す
  - `@MainActor final class WindowStore`
    - `init(optionsProvider: @escaping () -> ListOptions)`
    - `func start()`
    - `func currentList() -> [WindowItem]`
    - `func element(for windowID: CGWindowID) -> AXUIElement?`
    - `func noteActivated(windowID: CGWindowID?, pid: pid_t)`(MRU 更新)
    - `var onChange: (() -> Void)?`

**実装上の決定:**
- 対象アプリ: `NSWorkspace.shared.runningApplications` のうち `.regular` で、自プロセス以外
- アプリごとに `AXUIElementCreateApplication(pid)` を作り、直後に `AXUIElementSetMessagingTimeout(app, 0.1)` を呼ぶ(Review Focus 2)
- `AXObserver` の通知: `kAXWindowCreatedNotification`, `kAXUIElementDestroyedNotification`, `kAXFocusedWindowChangedNotification`, `kAXTitleChangedNotification`, `kAXWindowMiniaturizedNotification`, `kAXWindowDeminiaturizedNotification`, `kAXApplicationHiddenNotification`, `kAXApplicationShownNotification`, `kAXApplicationActivatedNotification`。ソースは main run loop の `.commonModes` に追加する
- `NSWorkspace` 通知: `didLaunchApplication`, `didTerminateApplication`, `didActivateApplication`, `activeSpaceDidChange`
- 採用するウィンドウ: `kAXSubroleAttribute` が `AXStandardWindow` / `AXDialog`、かつサイズが 50x50 以上、かつ `windowID` が取れるもの
- 状態: `isMinimized` は `kAXMinimizedAttribute`、`isAppHidden` は `NSRunningApplication.isHidden`、`isFullscreen` は `"AXFullScreen"` 属性
- `isOnCurrentSpace` は、窓の所属デスクトップが `currentSpaceIDs()` と交わるかで決める。SpaceInfo が使えなければ true
- 初期 MRU: `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` の順(前面が先)に `appendIfMissing`。ウィンドウ ID と PID 以外のキーは読まない
- `activeSpaceDidChange` と `didActivateApplication` では、全アプリの AX ウィンドウを再列挙して新規分を追加する。あわせて、`CGWindowListCopyWindowInfo(.optionAll, …)` に存在しない ID をキャッシュから削除する。窓をキャッシュから消すのは、この照合・破棄通知・アプリ終了のときだけ(別デスクトップに移っただけの窓は消さない)
- ウィンドウなしアプリ: 採用ウィンドウ 0 個の対象アプリ。並びはアプリのアクティブ化 MRU(`MRUOrder<pid_t>`)
- `currentList()` は `buildList(windows: mru.sorted(...), windowlessApps: ..., options: optionsProvider())` を返すだけにする(AX 呼び出しをしない)

- [ ] **Step 1: 上記 4 ファイルを実装**
- [ ] **Step 2: `main.swift` に `--dump-windows` を追加**
  - 引数があればアプリを起動せずに、WindowStore を作って `start()` → `RunLoop.main.run(until: now+0.5)` → `currentList()` を 1 行 1 項目で出力して終了する
  - 出力形式: `windowID\tpid\tappName\ttitle\tstatusLabel`
- [ ] **Step 3: 検証**
  - `swift build && .build/debug/WindowSwitcher --dump-windows`
  - 端末アプリにアクセシビリティ許可が必要。無ければユーザーに付与を依頼する
  - 期待: 開いているウィンドウが MRU 順で並ぶ。最小化した窓に「最小化」、ウィンドウを全部閉じた Finder に「ウィンドウなし」が付く
- [ ] **Step 4: 手動確認(Review Focus 2)** — `kill -STOP <あるアプリの pid>` で止めた状態で `--dump-windows` が 1 秒以内に終わる。確認後は `kill -CONT`
- [ ] **Step 5: `swift test` が引き続き全パス → コミット** `feat: window store with AX observers and space info`

---

### Task 5: 前面化

**Files:**
- Create: `Sources/WindowSwitcher/WindowActivator.swift`
- Modify: `Sources/WindowSwitcher/main.swift`(`--activate <windowID>`)

**Interfaces:**
- Consumes: `PrivateAPI`, `WindowItem`, `WindowStore.element(for:)`
- Produces: `@MainActor enum WindowActivator { static func activate(_ item: WindowItem, element: AXUIElement?) }`

**手順(この順で):**
1. アプリが非表示なら `NSRunningApplication(processIdentifier:)?.unhide()`
2. `element` があり、最小化中なら `kAXMinimizedAttribute` に false を設定
3. `getProcessForPID` で PSN を得て、`setFrontProcess(&psn, windowID ?? 0, 0x200 /* kCPSUserGenerated */)` を呼ぶ
4. windowID があれば、下の makeKeyWindow を実行
5. `element` があれば `AXUIElementPerformAction(element, kAXRaiseAction)` を実行
6. 非公開 API が無いとき、または手順 3 が失敗したときは、`NSRunningApplication.activate()` + 手順 5 にフォールバックする
7. `element` が無い、または AX 呼び出しが `.invalidUIElement` を返す(窓が既に閉じた)ときは、アプリの前面化だけ行って戻る(Review Focus 3)

makeKeyWindow(AltTab と同じバイト列。仕様から導けないため明記する):

```swift
var bytes = [UInt8](repeating: 0, count: 0xf8)
bytes[0x04] = 0xf8
bytes[0x3a] = 0x10
withUnsafeBytes(of: windowID) { for i in 0..<4 { bytes[0x3c + i] = $0[i] } }
for i in 0..<0x10 { bytes[0x20 + i] = 0xff }
bytes[0x08] = 0x01; _ = post(&psn, &bytes)
bytes[0x08] = 0x02; _ = post(&psn, &bytes)
```

- [ ] **Step 1: 実装**
- [ ] **Step 2: `--activate <windowID>` を追加**
  - 指定 ID を WindowStore から引いて activate し、0.3 秒後に終了する
  - 経過時間を `ContinuousClock` で測って出力する
- [ ] **Step 3: 検証**
  - `--dump-windows` で得た別アプリの窓 ID、最小化中の窓 ID、存在しない ID(`999999`)の 3 通りで実行する
  - 期待: 前 2 つはその窓が最前面でキー入力を受ける状態になり、表示時間は 50ms 未満。存在しない ID はエラー表示のみでクラッシュしない
- [ ] **Step 4: コミット** `feat: fast window activation via SkyLight with fallback`

---

### Task 6: パネルとアイコンキャッシュ

**Files:**
- Create: `Sources/WindowSwitcher/SwitcherPanel.swift`, `IconCache.swift`, `Perf.swift`
- Modify: `Sources/WindowSwitcher/main.swift`(`--demo-panel`)

**Interfaces:**
- Consumes: `WindowItem`
- Produces:
  - `@MainActor final class IconCache { func icon(for pid: pid_t) -> NSImage }`
    - `NSRunningApplication.icon` を 32pt にしてキャッシュ。アプリ終了時は `invalidate(pid:)`
  - `@MainActor final class SwitcherPanel`
    - `init(icons: IconCache)`
    - `func show(items: [WindowItem], selected: Int)`
    - `func select(_ index: Int)`
    - `func hide()`
    - `var onClick: ((Int) -> Void)?`
  - `enum Perf { static func measure(_ label: String, since start: ContinuousClock.Instant) }`
    - `Logger(subsystem: "local.window-switcher", category: "perf")` に `"<label> <ms>ms"` を出力する

**実装上の決定:**
- パネル
  - `NSPanel(styleMask: [.nonactivatingPanel, .borderless])` を init で 1 度だけ生成する
  - `level = .popUpMenu`
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]`
  - `hidesOnDeactivate = false`、`becomesKeyOnlyIfNeeded = true`
- 背景: `NSVisualEffectView`(`.hudWindow` マテリアル、角丸 12)
- 行
  - 高さ 40、幅は 640 固定
  - アイコン 32、アプリ名(太字)、タイトル(通常)、右端に状態ラベル
  - `isDimmed` のときは文字とアイコンを alpha 0.5 にする
  - 選択行は `NSColor.selectedContentBackgroundColor` で塗る
  - 行ビューは配列で保持して再利用し、足りない分だけ生成する
- 表示位置: `NSEvent.mouseLocation` を含む `NSScreen` の中央
- 最大高さは画面高の 80%。超えた分は `NSScrollView` に入れ、`select` のたびに選択行を `scrollToVisible` する(Review Focus 4)
- 表示は `orderFrontRegardless()`。自分はアクティブにならない
- 行クリック(`mouseDown`)で `onClick(index)` を呼ぶ

- [ ] **Step 1: 実装**
- [ ] **Step 2: `--demo-panel` を追加**
  - WindowStore の一覧でパネルを表示し、0.5 秒ごとに選択を進め、5 秒後に終了する
  - 表示にかかった時間を `Perf.measure("show", …)` で出す
- [ ] **Step 3: 検証**
  - `swift build && .build/debug/WindowSwitcher --demo-panel`
  - 期待: パネルがマウスのある画面の中央に出て、選択が動く。`show` は 16ms 未満(`log stream --predicate 'subsystem == "local.window-switcher"'` で確認)
  - 見た目の確認はユーザーに依頼する
- [ ] **Step 4: 手動確認(Review Focus 4)** — 窓を 25 個ほど開いた状態で選択が画面外に出ないこと
- [ ] **Step 5: コミット** `feat: switcher panel with reusable rows and icon cache`

---

### Task 7: ホットキーと全体の配線(ここで実用可能になる)

**Files:**
- Create: `Sources/WindowSwitcher/HotkeyController.swift`, `NativeSwitcher.swift`
- Modify: `Sources/WindowSwitcher/AppDelegate.swift`

**Interfaces:**
- Consumes: `classify`, `isModifierReleased`, `SwitchStateMachine`, `InputDeduper`, `WindowStore`, `SwitcherPanel`, `WindowActivator`, `PrivateAPI`
- Produces:
  - `@MainActor final class HotkeyController`
    - `init(shortcut: Shortcut, onInput: @escaping (KeyInput) -> Void)`
    - `func start()`, `func stop()`
    - `func update(shortcut: Shortcut)`
    - `func setActive(_ active: Bool)`
    - `var isPaused: Bool`(Task 8 の記録中に true にする)
  - `enum NativeSwitcher { static func disable(for shortcut: Shortcut); static func restore() }`
    - symbolic hotkey 1(commandTab)と 2(commandShiftTab)を対象にする
    - `disable` は、shortcut が keyCode 48 かつ修飾キーが `[.command]` のときだけ無効化し、それ以外では restore する

**実装上の決定:**
- Carbon
  - `InstallEventHandler(GetEventDispatcherTarget(), …, kEventHotKeyPressed)` を 1 つ設置する
  - 常時登録: `RegisterEventHotKey(shortcut.keyCode, mods.carbonFlags)`。ショートカットが shift を含まない場合は shift 付きも登録する
  - アクティブ中のみ: 修飾キー + 125 / 126 / 53 を追加登録し、非アクティブで解除する
  - Carbon からの入力は `InputDeduper.accept(…, from: .carbon, isRepeat: false)` を通す
- EventTap
  - `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: keyDown|keyUp|flagsChanged)`
  - 非アクティブ時は全イベントを素通しする(Carbon に初回押下を渡すため)
  - アクティブ時は keyDown を `classify` → deduper(`isRepeat` は `keyboardEventAutorepeat` フィールド)→ `onInput` に渡し、keyDown / keyUp はすべて飲み込む(nil を返す)
  - flagsChanged は `isModifierReleased` なら `.modifiersReleased` を渡す(素通しする)
  - `.tapDisabledByTimeout` / `.tapDisabledByUserInput` を受けたら即座に `CGEvent.tapEnable(tap:, enable: true)`
  - タップを作れない場合でも Carbon とポーリングで動作を続ける
- ポーリング: アクティブ中だけ 10ms 間隔の `Timer`(`.common` モード)を動かす。`CGEventSource.flagsState(.combinedSessionState)` が `isModifierReleased` を満たしたら `.modifiersReleased` を渡す。EventTap とポーリングで二重に確定しないよう、状態機械の `isActive` で弾く
- AppDelegate の配線
  - `onInput` → `stateMachine.handle(input, itemCount: currentItems.count)`
  - `.show`: その時点の `store.currentList()` を `currentItems` に固定して `panel.show`、`hotkeys.setActive(true)`、`Perf.measure("show")`
  - `.move`: `panel.select`
  - `.commit(i)`: `panel.hide()` → `WindowActivator.activate(currentItems[i], element: store.element(for:))` → `store.noteActivated` → `setActive(false)` → `Perf.measure("activate")`
  - `.cancel`: `panel.hide()`, `setActive(false)`
  - `panel.onClick = { onInput(.click(index: $0)) }`
- 権限: 起動時に `AXIsProcessTrustedWithOptions([prompt: true])` を呼ぶ。未許可なら 1 秒間隔で確認し、許可されたら `store.start()` と `hotkeys.start()` を実行する。ステータスメニューに「アクセシビリティ許可待ち」を表示する
- 標準 cmd+tab の扱い
  - 起動時は `NativeSwitcher.restore()` してから `disable(for:)` を呼ぶ(Review Focus 1)
  - `applicationWillTerminate` と、SIGTERM / SIGINT の `DispatchSource.makeSignalSource` で `restore()` してから終了する

- [ ] **Step 1: 実装**
- [ ] **Step 2: `make install`**(ad-hoc 署名なら許可の付け直しが必要なことをユーザーに伝える)
- [ ] **Step 3: 手動検証(ユーザーと一緒に)**
  - cmd+tab を押すとパネルが即座に出て、離すと直前の窓に切り替わる
  - tab の連打・押しっぱなし、shift+tab、↑↓、esc、クリックがすべて仕様どおり
  - 最小化窓・非表示アプリ・ウィンドウなしアプリを選ぶと前面に来る
  - ターミナルの「セキュアキーボード入力」を ON にしても切り替えられる
  - パネル表示中に `a` を押しても前面アプリに `⌘A` が届かない
  - `log stream` で show < 16ms、activate < 50ms
- [ ] **Step 4: 手動検証(Review Focus 1)**
  - `pkill -TERM WindowSwitcher` の後、標準の cmd+tab(アプリスイッチャー)が使える
  - `pkill -KILL` の後に再起動・終了しても、標準の cmd+tab が戻る
- [ ] **Step 5: コミット** `feat: hotkey handling and end-to-end switching`

---

### Task 8: 設定画面

**Files:**
- Create: `Sources/WindowSwitcher/Settings.swift`, `SettingsView.swift`
- Modify: `Sources/WindowSwitcher/AppDelegate.swift`

**Interfaces:**
- Consumes: `Shortcut`, `WindowScope`, `ListOptions`, `HotkeyController.update(shortcut:)`, `.isPaused`, `NativeSwitcher`
- Produces:
  - `@MainActor final class Settings: ObservableObject`
    - `@Published var shortcut: Shortcut`(UserDefaults キー `shortcut`、JSON)
    - `@Published var scope: WindowScope`(キー `scope`、初期値 `.includeMinimizedHidden`)
    - `@Published var includeFullscreen: Bool`(キー `includeFullscreen`、初期値 true)
    - `var listOptions: ListOptions`
    - `var launchAtLogin: Bool`(`SMAppService.mainApp` の status / register / unregister)
  - `struct SettingsView: View`
  - `struct ShortcutRecorder: NSViewRepresentable`

**実装上の決定:**
- メニューに「設定…」を追加する。`NSHostingController(rootView: SettingsView)` を持つ `NSWindow` を 1 つ使い回し、開くときだけ `NSApp.activate()` する
- 設定画面の項目
  - ショートカット記録欄
  - 範囲(ラジオ 3 択。「今のデスクトップのみ」「最小化・非表示も含める」「全デスクトップ」)
  - 「フルスクリーンアプリを含める」(範囲が全デスクトップのときは無効表示)
  - 「ログイン時に起動」
- ShortcutRecorder
  - クリックで記録モードに入る。その間は `hotkeys.isPaused = true` にし、`NativeSwitcher.restore()` は呼ばない
  - `NSEvent.addLocalMonitorForEvents(.keyDown)` で 1 打鍵を受ける
  - `keyLabel` は、tab なら "⇥"、space なら "Space"、それ以外は `charactersIgnoringModifiers?.uppercased()` にする
  - `isValid` でなければ「修飾キーを含めてください(esc・↑・↓は使えません)」と表示して記録を続ける。esc 単独は記録キャンセル
  - 確定・キャンセルで isPaused を false に戻す(Review Focus 5)
- 変更の反映: `shortcut` の変更で `hotkeys.update` と `NativeSwitcher.disable(for:)` を呼ぶ。`scope` / `includeFullscreen` は `optionsProvider` 経由で次回表示時に効く

- [ ] **Step 1: 実装**
- [ ] **Step 2: `make install` → 手動検証**
  - ショートカットを ⌥⇥ に変えると即座に効く。標準の cmd+tab が戻っている
  - ⌘⇥ に戻すと、標準の cmd+tab が再び無効になる
  - 範囲 1/2/3 で一覧が変わる
  - ログイン時に起動が、システム設定の「ログイン項目」に反映される
  - 設定は再起動後も残る
- [ ] **Step 3: 手動検証(Review Focus 5)** — 記録欄で ⌘⇥ を押してもパネルが出ない
- [ ] **Step 4: コミット** `feat: settings window with shortcut recorder`

---

### Task 9: 別デスクトップとフルスクリーンのウィンドウ(最後・高リスク)

**Files:**
- Create: `Sources/WindowSwitcher/RemoteWindowFinder.swift`
- Modify: `Sources/WindowSwitcher/WindowStore.swift`

**Interfaces:**
- Consumes: `PrivateAPI.createWithRemoteToken`, `AXUIElement.windowID`, `SpaceInfo`
- Produces: `enum RemoteWindowFinder { static func windows(pid: pid_t, excluding: Set<CGWindowID>) -> [(CGWindowID, AXUIElement)] }`

**方式:**
- AX は現在のデスクトップの窓しか返さない。そこで、要素 ID を 0..<1000 で総当たりしてリモートトークンから AX 要素を作り、subrole と windowID で絞る
- トークンは 20 バイト: `pid`(Int32 LE)+ `0`(Int32)+ `0x636f636f`(Int32 LE)+ `elementID`(UInt64 LE)
- `excluding` に含まれる ID と、Task 4 の採用条件を満たさない要素は捨てる。既知の窓をすべて見つけた時点で打ち切ってよい(対象は `CGWindowListCopyWindowInfo(.optionAll)` で得た、その pid の窓 ID 集合)

**組み込み:**
- WindowStore の起動時・アプリ起動時・`activeSpaceDidChange` のときに、`DispatchQueue.global(qos: .utility)` で実行し、結果を main に戻してキャッシュへ追加する
- キー押下の経路では呼ばない
- `createWithRemoteToken` が無ければ何もしない
- 解決した窓の `isOnCurrentSpace` / `isFullscreen` は SpaceInfo で設定する

- [ ] **Step 1: 実装**
- [ ] **Step 2: 検証**
  - デスクトップ 2 に窓を置き、フルスクリーンの Safari を 1 つ作る
  - `--dump-windows` に「別デスクトップ」「フルスクリーン」の行が出る
  - 範囲 3、または範囲 2 + フルスクリーン ON でそれらを選ぶと、デスクトップが切り替わって前面に来る
  - アイドル時 CPU が 0% 付近(アクティビティモニタ)
- [ ] **Step 3: 動かない場合** — 原因(どの API が nil か、どの段階で失敗したか)を記録してユーザーに報告し、相談する。Task 1〜8 の機能を壊さない
- [ ] **Step 4: コミット** `feat: windows on other spaces and fullscreen apps`

---

### Task 10: 仕上げの計測とチェックリスト

**Files:**
- Create: `README.md`(ビルド・インストール・権限・`make cert` の手順のみ)

- [ ] **Step 1: README を書く**
- [ ] **Step 2: 仕様の手動チェックリストを `make install` 済みのアプリで通す**
  - 複数ウィンドウ / 最小化 / 非表示アプリ / ウィンドウなしアプリ / セキュア入力中 / 別デスクトップ / フルスクリーンアプリ上 / 外部ディスプレイ / ショートカット変更 / 終了時の cmd+tab 復元
  - 結果を表にしてユーザーに報告する
- [ ] **Step 3: `log stream` で show・activate の実測値を 20 回分集め、中央値と最大値を報告する**
- [ ] **Step 4: コミット** `docs: README and verification results`
