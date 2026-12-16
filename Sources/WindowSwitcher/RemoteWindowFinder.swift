@preconcurrency import ApplicationServices
import Foundation

/// 別デスクトップのウィンドウの AX 要素を得る。
/// AX は現在のデスクトップの窓しか返さないため、リモートトークンから要素 ID を総当たりで作り、
/// 欲しい窓 ID に一致するものを探す(AltTab と同じ方式)。
enum RemoteWindowFinder {
    static let maxElementID: UInt64 = 1000

    static func windows(pid: pid_t, wanted: Set<CGWindowID>) -> [(CGWindowID, AXUIElement)] {
        guard let create = PrivateAPI.createWithRemoteToken, !wanted.isEmpty else { return [] }
        // トークン 20 バイト: pid(Int32 LE) + 0(Int32) + 0x636f636f(Int32 LE) + elementID(UInt64 LE)
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid.littleEndian) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f).littleEndian) { Data($0) })

        var remaining = wanted
        var found: [(CGWindowID, AXUIElement)] = []
        for elementID in 0..<maxElementID {
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID.littleEndian) { Data($0) })
            guard let el = create(token as CFData)?.takeRetainedValue(),
                  let id = el.windowID, remaining.contains(id) else { continue }
            let subrole = el.string(kAXSubroleAttribute)
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
            found.append((id, el))
            remaining.remove(id)
            if remaining.isEmpty { break }
        }
        return found
    }
}
