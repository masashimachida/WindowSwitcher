import AppKit

/// メニューバー用アイコン(テンプレート画像)。アプリアイコンと同じ「斜めに重なった 3 枚のウィンドウ」の白黒版。
enum MenuBarIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let windows = [
                CGRect(x: 1.5, y: 2.0, width: 9.5, height: 7.0),
                CGRect(x: 4.0, y: 4.75, width: 9.5, height: 7.0),
                CGRect(x: 6.5, y: 7.5, width: 10.0, height: 8.0),
            ]
            for (i, r) in windows.enumerated() {
                let path = CGPath(roundedRect: r, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
                // 手前の窓と重なる部分を消してから描く(線が重ならないように)
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.addPath(CGPath(roundedRect: r.insetBy(dx: -1.1, dy: -1.1), cornerWidth: 2.4, cornerHeight: 2.4, transform: nil))
                ctx.fillPath()
                ctx.restoreGState()
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.setStrokeColor(NSColor.black.cgColor)
                if i == windows.count - 1 {
                    // 手前の窓: 塗りつぶし + タイトルバーの区切り線を抜く
                    ctx.addPath(path)
                    ctx.fillPath()
                    ctx.saveGState()
                    ctx.setBlendMode(.clear)
                    ctx.fill(CGRect(x: r.minX, y: r.minY + 2.4, width: r.width, height: 0.9))
                    ctx.restoreGState()
                } else {
                    ctx.setLineWidth(1.2)
                    ctx.addPath(CGPath(roundedRect: r.insetBy(dx: 0.6, dy: 0.6), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
                    ctx.strokePath()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
