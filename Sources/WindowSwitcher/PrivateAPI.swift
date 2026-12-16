import AppKit
import ApplicationServices

/// 非公開 API はすべてここに集約し、dlsym で解決する。
/// 解決できなければ nil のまま(呼び出し側は公開 API にフォールバックする)。
enum PrivateAPI {
    typealias CGSConnectionID = Int32

    private static let skyLight: UnsafeMutableRawPointer? =
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

    private static func load<T>(_ name: String, as _: T.Type) -> T? {
        let sym = (skyLight.flatMap { dlsym($0, name) }) ?? dlsym(rtldDefault, name)
        guard let sym else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    static let getWindow = load("_AXUIElementGetWindow",
        as: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    static let mainConnection = load("CGSMainConnectionID",
        as: (@convention(c) () -> CGSConnectionID).self)
    static let copyManagedDisplaySpaces = load("CGSCopyManagedDisplaySpaces",
        as: (@convention(c) (CGSConnectionID) -> Unmanaged<CFArray>?).self)
    static let copySpacesForWindows = load("CGSCopySpacesForWindows",
        as: (@convention(c) (CGSConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?).self)
    static let setSymbolicHotKeyEnabled = load("CGSSetSymbolicHotKeyEnabled",
        as: (@convention(c) (Int32, Bool) -> CGError).self)
    static let isSymbolicHotKeyEnabled = load("CGSIsSymbolicHotKeyEnabled",
        as: (@convention(c) (Int32) -> Bool).self)
    static let setFrontProcess = load("_SLPSSetFrontProcessWithOptions",
        as: (@convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError).self)
    static let postEventRecordTo = load("SLPSPostEventRecordTo",
        as: (@convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError).self)
    static let getProcessForPID = load("GetProcessForPID",
        as: (@convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus).self)
    static let createWithRemoteToken = load("_AXUIElementCreateWithRemoteToken",
        as: (@convention(c) (CFData) -> Unmanaged<AXUIElement>?).self)

    static func availability() -> [String: Bool] {
        [
            "_AXUIElementGetWindow": getWindow != nil,
            "CGSMainConnectionID": mainConnection != nil,
            "CGSCopyManagedDisplaySpaces": copyManagedDisplaySpaces != nil,
            "CGSCopySpacesForWindows": copySpacesForWindows != nil,
            "CGSSetSymbolicHotKeyEnabled": setSymbolicHotKeyEnabled != nil,
            "CGSIsSymbolicHotKeyEnabled": isSymbolicHotKeyEnabled != nil,
            "_SLPSSetFrontProcessWithOptions": setFrontProcess != nil,
            "SLPSPostEventRecordTo": postEventRecordTo != nil,
            "GetProcessForPID": getProcessForPID != nil,
            "_AXUIElementCreateWithRemoteToken": createWithRemoteToken != nil,
        ]
    }
}
