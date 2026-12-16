// アプリアイコン(AppIcon.icns)を描いて作る。
// 使い方: swift scripts/make-icon.swift <出力先.icns> [プレビュー.png]
// 図柄: 角丸の背景に、斜めに重なった 3 枚のウィンドウ(手前ほど不透明)。
import AppKit

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: make-icon.swift <out.icns> [preview.png]\n".data(using: .utf8)!)
    exit(2)
}
let outICNS = URL(fileURLWithPath: args[1])
let preview = args.count >= 3 ? URL(fileURLWithPath: args[2]) : nil

/// 1024x1024 の座標系(左上原点)で描く
func drawIcon(in ctx: CGContext) {
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)

    // 背景(macOS のアイコングリッド: 824pt 角、角丸 185pt)
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(bodyPath)
    ctx.setFillColor(CGColor(red: 0.30, green: 0.33, blue: 0.95, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        CGColor(red: 0.42, green: 0.47, blue: 1.00, alpha: 1),
        CGColor(red: 0.24, green: 0.17, blue: 0.72, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    // ウィンドウ 3 枚(奥 → 手前)
    let size = CGSize(width: 500, height: 370)
    let origins = [CGPoint(x: 204, y: 232), CGPoint(x: 262, y: 314), CGPoint(x: 320, y: 396)]
    let alphas: [CGFloat] = [0.32, 0.58, 1.0]
    for (i, o) in origins.enumerated() {
        let r = CGRect(origin: o, size: size)
        let path = CGPath(roundedRect: r, cornerWidth: 42, cornerHeight: 42, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: CGColor(gray: 0, alpha: 0.28))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(gray: 1, alpha: alphas[i]))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // 手前のウィンドウの中身: タイトルバー、信号機ボタン、本文の線
    let front = CGRect(origin: origins[2], size: size)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: front, cornerWidth: 42, cornerHeight: 42, transform: nil))
    ctx.clip()
    ctx.setFillColor(CGColor(red: 0.91, green: 0.92, blue: 0.97, alpha: 1))
    ctx.fill(CGRect(x: front.minX, y: front.minY, width: front.width, height: 78))
    ctx.restoreGState()

    let dotColors = [
        CGColor(red: 1.00, green: 0.37, blue: 0.34, alpha: 1),
        CGColor(red: 1.00, green: 0.74, blue: 0.18, alpha: 1),
        CGColor(red: 0.16, green: 0.79, blue: 0.26, alpha: 1),
    ]
    for (i, c) in dotColors.enumerated() {
        ctx.setFillColor(c)
        ctx.fillEllipse(in: CGRect(x: front.minX + 36 + CGFloat(i) * 46, y: front.minY + 25, width: 28, height: 28))
    }

    ctx.setFillColor(CGColor(red: 0.80, green: 0.82, blue: 0.92, alpha: 1))
    let lines: [CGFloat] = [380, 300, 340]
    for (i, w) in lines.enumerated() {
        let r = CGRect(x: front.minX + 50, y: front.minY + 128 + CGFloat(i) * 62, width: w, height: 26)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 13, cornerHeight: 13, transform: nil))
        ctx.fillPath()
    }
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    let ctx = g.cgContext
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(in: ctx)
    g.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try! fm.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmp) }

for base in [16, 32, 128, 256, 512] {
    try! png(pixels: base).write(to: tmp.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(pixels: base * 2).write(to: tmp.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
if let preview { try! png(pixels: 1024).write(to: preview) }

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", tmp.path, "-o", outICNS.path]
try! p.run()
p.waitUntilExit()
exit(p.terminationStatus)
