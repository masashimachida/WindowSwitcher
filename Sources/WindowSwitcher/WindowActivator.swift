import AppKit
@preconcurrency import ApplicationServices
import SwitcherCore

@MainActor
enum WindowActivator {
    private static let kCPSUserGenerated: UInt32 = 0x200
    private static let axQueue = DispatchQueue(label: "local.window-switcher.ax", qos: .userInteractive)

    /// 窓を前面化する。窓が既に無い場合はアプリの前面化だけ行う。
    static func activate(_ item: WindowItem, element: AXUIElement?) {
        let app = NSRunningApplication(processIdentifier: item.pid)
        if app?.isHidden == true { app?.unhide() }

        let windowID = element == nil ? nil : item.windowID
        if !frontProcess(pid: item.pid, windowID: windowID) {
            app?.activate()
        }
        if let el = element {
            // AX 呼び出しは対象アプリの応答待ちで最大 100ms ほどかかるため、メインスレッド(キー入力の経路)を塞がない。
            // 最小化状態は通知で追跡済みの item.isMinimized を使い、ここでは問い合わせない。
            let minimized = item.isMinimized
            axQueue.async {
                if minimized { el.set(kAXMinimizedAttribute, kCFBooleanFalse) }
                _ = AXUIElementPerformAction(el, kAXRaiseAction as CFString)
            }
        }
    }

    /// 窓の閉じるボタンを押す。保存確認などで閉じないことがあるので、一覧からは消滅の通知を受けて消す。
    static func close(_ element: AXUIElement) {
        axQueue.async {
            guard let button = element.element(kAXCloseButtonAttribute) else { return }
            _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    /// アプリを通常終了する(強制終了はしない)。Finder は対象外。
    static func quit(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != "com.apple.finder" else { return }
        app.terminate()
    }

    /// 自分自身(設定画面)を前面化する
    static func bringSelfToFront(windowID: CGWindowID) {
        if !frontProcess(pid: getpid(), windowID: windowID) {
            NSApp.activate()
        }
    }

    /// SkyLight で前面化する。使えなければ false。
    private static func frontProcess(pid: pid_t, windowID: CGWindowID?) -> Bool {
        guard let getPSN = PrivateAPI.getProcessForPID, let setFront = PrivateAPI.setFrontProcess else { return false }
        var psn = ProcessSerialNumber()
        guard getPSN(pid, &psn) == noErr else { return false }
        guard setFront(&psn, windowID ?? 0, kCPSUserGenerated) == .success else { return false }
        if let windowID { makeKeyWindow(&psn, windowID) }
        return true
    }

    /// AltTab と同じイベントレコードでキーウィンドウにする
    private static func makeKeyWindow(_ psn: inout ProcessSerialNumber, _ windowID: CGWindowID) {
        guard let post = PrivateAPI.postEventRecordTo else { return }
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        withUnsafeBytes(of: windowID) { for i in 0..<4 { bytes[0x3c + i] = $0[i] } }
        for i in 0..<0x10 { bytes[0x20 + i] = 0xff }
        bytes[0x08] = 0x01
        _ = post(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = post(&psn, &bytes)
    }
}
