import AppKit

@MainActor
final class IconCache {
    private var cache: [pid_t: NSImage] = [:]
    private let size = NSSize(width: 32, height: 32)

    func icon(for pid: pid_t) -> NSImage {
        if let img = cache[pid] { return img }
        let src = NSRunningApplication(processIdentifier: pid)?.icon ?? NSWorkspace.shared.icon(for: .application)
        let img = NSImage(size: size, flipped: false) { rect in
            src.draw(in: rect)
            return true
        }
        cache[pid] = img
        return img
    }

    func invalidate(pid: pid_t) { cache.removeValue(forKey: pid) }
}
