import AppKit
import SwiftUI
import SwitcherCore

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let onRecordingChange: (Bool) -> Void

    var body: some View {
        Form {
            LabeledContent("ショートカット") {
                ShortcutRecorder(shortcut: $settings.shortcut, onRecordingChange: onRecordingChange)
            }
            Picker("一覧に出すウィンドウ", selection: $settings.scope) {
                Text("今のデスクトップのみ").tag(WindowScope.currentSpaceVisible)
                Text("最小化・非表示も含める").tag(WindowScope.includeMinimizedHidden)
                Text("全デスクトップ").tag(WindowScope.allSpaces)
            }
            .pickerStyle(.radioGroup)
            Picker("パネルの大きさ", selection: $settings.panelScale) {
                Text("標準").tag(1.0)
                Text("大").tag(1.25)
                Text("特大").tag(1.5)
                Text("最大").tag(1.75)
            }
            .pickerStyle(.segmented)
            Toggle("フルスクリーンアプリを含める", isOn: $settings.includeFullscreen)
                .disabled(settings.scope == .allSpaces)
            Toggle("ウィンドウのないアプリを含める", isOn: $settings.includeWindowless)
            Toggle("範囲外のウィンドウしかないアプリも 1 行で出す", isOn: $settings.includeOutOfScopeApps)
                .disabled(settings.scope == .allSpaces)
                .help("最小化・非表示・別デスクトップなど、一覧の範囲外のウィンドウしかないアプリを 1 行で出す")
            Toggle("ログイン時に起動", isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.launchAtLogin = $0 }
            ))
        }
        .padding(20)
        // 幅を固定するとラベルや長い項目が左右で切れるため、中身に合わせる
        .fixedSize()
    }
}

/// クリックして記録モードに入り、次の 1 打鍵をショートカットとして記録する
struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut
    let onRecordingChange: (Bool) -> Void

    @State private var recording = false
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(recording ? "キーを押してください…(esc で取消)" : shortcut.displayString) {
                recording ? stop() : start()
            }
            .frame(minWidth: 160, alignment: .leading)
            if let message {
                Text(message).font(.caption).foregroundStyle(.red)
            }
        }
        .onDisappear { stop() }
        // 設定画面からフォーカスが外れたら記録をやめる。記録中は切り替えも標準の cmd+tab も止めているため、
        // 記録モードのまま他のアプリへ移るとキーボードでの切り替え手段がなくなる。
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
    }

    private func start() {
        recording = true
        message = nil
        onRecordingChange(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        onRecordingChange(false)
    }

    private func handle(_ event: NSEvent) {
        let mods = ModifierSet(cgFlags: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)))
        if event.keyCode == 53, mods.isEmpty {
            message = nil
            stop()
            return
        }
        let s = Shortcut(keyCode: event.keyCode, modifiers: mods,
                         keyLabel: keyLabel(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers))
        guard s.isValid else {
            message = "修飾キーを含めてください(esc・↑・↓は使えません)"
            return
        }
        message = nil
        shortcut = s
        stop()
    }
}
