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

        var element = element
        if let el = element, item.isMinimized || (el.bool(kAXMinimizedAttribute) ?? false) {
            if el.set(kAXMinimizedAttribute, kCFBooleanFalse) == .invalidUIElement { element = nil }
        }

        let windowID = element == nil ? nil : item.windowID
        if !frontProcess(pid: item.pid, windowID: windowID) {
            app?.activate()
        }
        if let el = element {
            // AXRaise は対象アプリの応答待ちで最大 100ms ほどかかるため、メインスレッドを塞がない
            axQueue.async { _ = AXUIElementPerformAction(el, kAXRaiseAction as CFString) }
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
