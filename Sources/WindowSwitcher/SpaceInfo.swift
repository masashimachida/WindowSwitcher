import CoreGraphics
import Foundation

/// CGS によるデスクトップ(Space)情報。API が無ければ空を返す。
enum SpaceInfo {
    private static var displays: [[String: Any]] {
        guard let cid = PrivateAPI.mainConnection?(),
              let arr = PrivateAPI.copyManagedDisplaySpaces?(cid)?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        return arr
    }

    /// 各ディスプレイで表示中のデスクトップ
    static func currentSpaceIDs() -> Set<UInt64> {
        Set(displays.compactMap { ($0["Current Space"] as? [String: Any])?["id64"] as? UInt64 })
    }

    /// フルスクリーンアプリのデスクトップ(type == 4)
    static func fullscreenSpaceIDs() -> Set<UInt64> {
        var r = Set<UInt64>()
        for d in displays {
            for s in d["Spaces"] as? [[String: Any]] ?? [] where (s["type"] as? Int) == 4 {
                if let id = s["id64"] as? UInt64 { r.insert(id) }
            }
        }
        return r
    }

    static func spaces(of windowIDs: [CGWindowID]) -> [CGWindowID: Set<UInt64>] {
        guard let cid = PrivateAPI.mainConnection?(), let copy = PrivateAPI.copySpacesForWindows else { return [:] }
        var r: [CGWindowID: Set<UInt64>] = [:]
        for id in windowIDs {
            guard let arr = copy(cid, 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber] else { continue }
            r[id] = Set(arr.map(\.uint64Value))
        }
        return r
    }
}
