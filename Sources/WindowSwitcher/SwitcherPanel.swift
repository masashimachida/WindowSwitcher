import AppKit
import SwitcherCore

/// 切り替えパネル。起動時に 1 度だけ生成し、以後は内容差し替えと表示・非表示のみ行う。
@MainActor
final class SwitcherPanel {
    // 倍率 1.0 のときの寸法
    static let baseWidth: CGFloat = 640
    static let baseRowHeight: CGFloat = 40
    static let basePadding: CGFloat = 8

    /// パネル全体の倍率(設定画面で変更)
    var scale: CGFloat = 1.25 {
        didSet { for row in rows { row.scale = scale } }
    }
    private var width: CGFloat { Self.baseWidth * scale }
    private var rowHeight: CGFloat { round(Self.baseRowHeight * scale) }
    private var padding: CGFloat { round(Self.basePadding * scale) }

    private let panel: NSPanel
    private let scroll: NSScrollView
    private let content = FlippedView()
    private let icons: IconCache
    private var rows: [RowView] = []
    private var count = 0
    private var selected = 0
    private var hover = HoverTracker()

    /// マウスを乗せて色が付いている行
    var hoveredRow: Int? { hover.row }

    /// 行の上でボタンを押したとき
    var onPress: ((Int) -> Void)?
    /// 押した行の上でボタンを離したとき
    var onClick: ((Int) -> Void)?

    init(icons: IconCache) {
        self.icons = icons
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.baseWidth, height: 100),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        panel.contentView = effect

        scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = content
        scroll.autoresizingMask = [.width, .height]
        effect.addSubview(scroll)

        content.onPointerMove = { [weak self] in self?.updateHover { $0.pointerMoved(to: $1) } }
        content.onPointerExit = { [weak self] in self?.updateHover { hover, _ in hover.pointerMoved(to: nil) } }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    func show(items: [WindowItem], selected: Int) {
        updateHover { hover, _ in hover.reset() }
        layoutRows(items)

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let height = panelHeight(in: vf)
        setPanelFrame(NSRect(x: vf.midX - width / 2, y: vf.midY - height / 2, width: width, height: height))

        markSelected(selected)
        scrollToSelected()
        panel.orderFrontRegardless()
        panel.display()
    }

    /// 表示中に行が減ったときの差し替え。続けて閉じられるよう、上端を固定して次の行をマウスの下に詰める。
    func update(items: [WindowItem], selected: Int) {
        layoutRows(items)
        let vf = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let height = panelHeight(in: vf)
        setPanelFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - height, width: width, height: height))
        markSelected(selected)
        updateHover { $0.scrolled(rowUnderPointer: $1) }
        // マウスで操作している間は、行がマウスの下から逃げないようスクロールしない
        if hover.row == nil { scrollToSelected() }
        panel.display()
    }

    private func layoutRows(_ items: [WindowItem]) {
        count = items.count
        while rows.count < count {
            let row = RowView(frame: .zero)
            row.scale = scale
            let index = rows.count
            row.onPress = { [weak self] in self?.onPress?(index) }
            row.onClick = { [weak self] in self?.onClick?(index) }
            rows.append(row)
            content.addSubview(row)
        }
        let rowWidth = width - padding * 2
        for (i, row) in rows.enumerated() {
            row.isHidden = i >= count
            guard i < count else { continue }
            row.frame = NSRect(x: 0, y: CGFloat(i) * rowHeight, width: rowWidth, height: rowHeight)
            row.configure(items[i], icon: icons.icon(for: items[i].pid))
        }
        content.frame = NSRect(x: 0, y: 0, width: rowWidth, height: CGFloat(count) * rowHeight)
    }

    private func panelHeight(in visibleFrame: NSRect) -> CGFloat {
        min(CGFloat(count) * rowHeight + padding * 2, visibleFrame.height * 0.8)
    }

    private func setPanelFrame(_ frame: NSRect) {
        panel.setFrame(frame, display: false)
        scroll.frame = NSRect(x: padding, y: padding, width: frame.width - padding * 2, height: frame.height - padding * 2)
    }

    private func markSelected(_ index: Int) {
        selected = min(index, max(count - 1, 0))
        for i in 0..<count { rows[i].isSelected = i == selected }
    }

    /// 初回表示はウィンドウのバッキングストア生成などで 60ms 前後かかる。起動時に透明で 1 度表示して済ませておく。
    func prewarm(items: [WindowItem]) {
        // 起動直後は一覧がまだ空のことがあるので、行ビューも作っておけるよう最低 12 行にする
        let filler = (0..<max(0, 12 - items.count)).map { _ in WindowItem(windowID: 0, pid: getpid(), appName: "", title: "") }
        let padded = items + filler
        panel.alphaValue = 0
        show(items: padded, selected: 0)
        hide()
        panel.alphaValue = 1
    }

    /// byKey: キー操作での移動。ホバーを外し、選択行が見えるようスクロールする
    func select(_ index: Int, byKey: Bool = true) {
        guard index >= 0, index < count else { return }
        if byKey { updateHover { hover, _ in hover.selectionMovedByKey() } }
        rows[selected].isSelected = false
        selected = index
        rows[selected].isSelected = true
        if byKey { scrollToSelected() }
    }

    func hide() {
        panel.orderOut(nil)
    }

    // MARK: - ホバー

    @objc private func didScroll() {
        updateHover { $0.scrolled(rowUnderPointer: $1) }
    }

    private func updateHover(_ change: (inout HoverTracker, Int?) -> Void) {
        let old = hover.row
        change(&hover, rowUnderPointer())
        guard hover.row != old else { return }
        if let old, old < rows.count { rows[old].isHovered = false }
        if let new = hover.row, new < rows.count { rows[new].isHovered = true }
    }

    private func rowUnderPointer() -> Int? {
        let p = content.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        guard content.visibleRect.contains(p) else { return nil }
        return rowIndex(atY: p.y, rowHeight: rowHeight, count: count)
    }

    private func scrollToSelected() {
        guard selected < count else { return }
        content.scrollToVisible(rows[selected].frame)
    }
}

private final class FlippedView: NSView {
    var onPointerMove: (() -> Void)?
    var onPointerExit: (() -> Void)?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // パネルはキーウィンドウにならず、アプリも前面に出ないため activeAlways が必要
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseMoved(with event: NSEvent) { onPointerMove?() }
    override func mouseExited(with event: NSEvent) { onPointerExit?() }
}

private final class RowView: NSView {
    private let iconView = NSImageView()
    private let appLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    var onPress: (() -> Void)?
    var onClick: (() -> Void)?

    var scale: CGFloat = 1 {
        didSet {
            guard scale != oldValue else { return }
            applyFonts()
            needsLayout = true
        }
    }

    var isSelected = false {
        didSet { if isSelected != oldValue { applyColors() } }
    }
    var isHovered = false {
        didSet { if isHovered != oldValue { applyColors() } }
    }
    private var isDimmed = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        iconView.imageScaling = .scaleProportionallyUpOrDown
        applyFonts()
        statusLabel.alignment = .right
        for l in [appLabel, titleLabel, statusLabel] {
            l.lineBreakMode = .byTruncatingTail
            l.cell?.truncatesLastVisibleLine = true
            addSubview(l)
        }
        addSubview(iconView)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func applyFonts() {
        appLabel.font = .boldSystemFont(ofSize: round(13 * scale))
        titleLabel.font = .systemFont(ofSize: round(13 * scale))
        statusLabel.font = .systemFont(ofSize: round(11 * scale))
        layer?.cornerRadius = round(6 * scale)
    }

    func configure(_ item: WindowItem, icon: NSImage) {
        iconView.image = icon
        appLabel.stringValue = item.appName
        titleLabel.stringValue = item.title
        statusLabel.stringValue = item.statusLabel ?? ""
        isDimmed = item.isDimmed
        applyColors()
        needsLayout = true
    }

    /// 選択中はアクセント色の背景に白い文字(Finder などの選択行と同じ)。薄く表示する行も、選択中は読めるよう不透明にする
    private func applyColors() {
        // cgColor は変換した時点の外観で固定されるため、このビューの外観(ライト / ダーク)で変換する
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelected {
                layer?.backgroundColor = NSColor.selectedContentBackgroundColor.cgColor
            } else {
                layer?.backgroundColor = isHovered ? NSColor.labelColor.withAlphaComponent(0.1).cgColor : nil
            }
        }
        let text: NSColor = isSelected ? .alternateSelectedControlTextColor : .labelColor
        appLabel.textColor = text
        titleLabel.textColor = text
        statusLabel.textColor = isSelected ? text.withAlphaComponent(0.8) : .secondaryLabelColor
        let alpha: CGFloat = isDimmed && !isSelected ? 0.5 : 1
        for v in [iconView, appLabel, titleLabel] as [NSView] { v.alphaValue = alpha }
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        let s = scale
        let icon = round(32 * s)
        let inset = round(8 * s)
        iconView.frame = NSRect(x: inset, y: (h - icon) / 2, width: icon, height: icon)
        let statusWidth: CGFloat = statusLabel.stringValue.isEmpty ? 0 : round(96 * s)
        let textH = ceil(appLabel.cell?.cellSize.height ?? 18)
        let textY = (h - textH) / 2
        let textX = inset + icon + inset
        // intrinsicContentSize は描画時の余白を含まず必ず省略表示になるため、cellSize を使う
        let appWidth = min(ceil(appLabel.cell?.cellSize.width ?? 0), round(180 * s))
        appLabel.frame = NSRect(x: textX, y: textY, width: appWidth, height: textH)
        let titleX = textX + appWidth + round(10 * s)
        titleLabel.frame = NSRect(x: titleX, y: textY, width: max(0, bounds.width - titleX - statusWidth - round(12 * s)), height: textH)
        statusLabel.frame = NSRect(x: bounds.width - statusWidth - inset, y: textY, width: statusWidth, height: textH)
    }

    override func mouseDown(with event: NSEvent) { onPress?() }

    /// 行の外で離したら切り替えない(ボタンと同じ)
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
}
