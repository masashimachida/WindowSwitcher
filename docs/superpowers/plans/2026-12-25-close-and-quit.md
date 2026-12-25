# ⌘W / ⌘Q Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans.

**Goal:** パネル表示中に ⌘W で窓を閉じ、⌘Q でアプリを終了する。
**Architecture:** 判定・選択・行の除去は SwitcherCore の純粋関数、AX と終了処理は WindowSwitcher 側。一覧の更新は WindowStore.onChange を使う。
**Tech Stack:** Swift 6 / AppKit / AX / Swift Testing
**Spec:** docs/superpowers/specs/2026-12-25-close-and-quit-design.md

## Review Focus
- 長押しで連続して閉じない(`allowsRepeat`)
- ⌘⇧Q・⌃W を誤って受けない(`classify`)
- 選択より上の行が消えても選択がずれない(`removingGone`)
- 全行が消えたらパネルを閉じる(`listChanged`)
- W/Q 自体がトリガーのショートカットではトリガーを優先する(`classify`)

### Task 1: SwitcherCore
**Files:** KeyClassifier.swift, SwitchStateMachine.swift, WindowItem.swift / Test: CloseQuitTests.swift
**Produces:** `KeyInput.closeWindow/.quitApp`, `KeyInput.allowsRepeat: Bool`, `SwitchAction.close(index:)/.quit(index:)`, `SwitchStateMachine.listChanged(selected:itemCount:) -> SwitchAction`, `removingGone(_:selected:exists:) -> (items: [WindowItem], selected: Int)`
- [x] CloseQuitTests.swift を書き、`swift test` の失敗を確認
- [x] 実装して `swift test` が全件成功

### Task 2: アプリ側
**Files:** HotkeyController.swift, WindowActivator.swift, WindowStore.swift, AppDelegate.swift, main.swift, README.md
**Produces:** `WindowActivator.close(_:)`, `WindowActivator.quit(pid:)`, `WindowStore.exists(_:) -> Bool`, デバッグ用 `--close <windowID>` / `--quit <pid>`
- [x] 実装、`swift build -c release` 成功
- [x] 自分で開いたアプリに対して `--close` / `--quit` を実行し、行が消えることを確認
