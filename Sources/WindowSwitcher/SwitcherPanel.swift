import AppKit
import SwitcherCore

/// 切り替えパネル。起動時に 1 度だけ生成し、以後は内容差し替えと表示・非表示のみ行う。
@MainActor
final class SwitcherPanel {
    static let width: CGFloat = 640
    static let rowHeight: CGFloat = 40
    static let padding: CGFloat = 8

    private let panel: NSPanel
    private let scroll: NSScrollView
    private let content = FlippedView()
    private let icons: IconCache
    private var rows: [RowView] = []
    private var count = 0
    private var selected = 0

    var onClick: ((Int) -> Void)?

    init(icons: IconCache) {
        self.icons = icons
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 100),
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
    }

    func show(items: [WindowItem], selected: Int) {
        count = items.count
        while rows.count < count {
            let row = RowView(frame: .zero)
            let index = rows.count
            row.onClick = { [weak self] in self?.onClick?(index) }
            rows.append(row)
            content.addSubview(row)
        }
        let rowWidth = Self.width - Self.padding * 2
        for (i, row) in rows.enumerated() {
            row.isHidden = i >= count
            guard i < count else { continue }
            row.frame = NSRect(x: 0, y: CGFloat(i) * Self.rowHeight, width: rowWidth, height: Self.rowHeight)
            row.configure(items[i], icon: icons.icon(for: items[i].pid))
        }
        content.frame = NSRect(x: 0, y: 0, width: rowWidth, height: CGFloat(count) * Self.rowHeight)

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let height = min(CGFloat(count) * Self.rowHeight + Self.padding * 2, vf.height * 0.8)
        panel.setFrame(NSRect(x: vf.midX - Self.width / 2, y: vf.midY - height / 2, width: Self.width, height: height), display: false)
        scroll.frame = NSRect(x: Self.padding, y: Self.padding, width: rowWidth, height: height - Self.padding * 2)

        self.selected = min(selected, max(count - 1, 0))
        for i in 0..<count { rows[i].isSelected = i == self.selected }
        scrollToSelected()
        panel.orderFrontRegardless()
        panel.display()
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

    func select(_ index: Int) {
        guard index >= 0, index < count else { return }
        rows[selected].isSelected = false
        selected = index
        rows[selected].isSelected = true
        scrollToSelected()
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func scrollToSelected() {
        guard selected < count else { return }
        content.scrollToVisible(rows[selected].frame)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class RowView: NSView {
    private let iconView = NSImageView()
    private let appLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    var onClick: (() -> Void)?

    var isSelected = false {
        didSet { layer?.backgroundColor = isSelected ? NSColor.selectedContentBackgroundColor.cgColor : nil }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        appLabel.font = .boldSystemFont(ofSize: 13)
        titleLabel.font = .systemFont(ofSize: 13)
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.alignment = .right
        for l in [appLabel, titleLabel, statusLabel] {
            l.lineBreakMode = .byTruncatingTail
            l.cell?.truncatesLastVisibleLine = true
            addSubview(l)
        }
        addSubview(iconView)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: WindowItem, icon: NSImage) {
        iconView.image = icon
        appLabel.stringValue = item.appName
        titleLabel.stringValue = item.title
        statusLabel.stringValue = item.statusLabel ?? ""
        let alpha: CGFloat = item.isDimmed ? 0.5 : 1
        for v in [iconView, appLabel, titleLabel] as [NSView] { v.alphaValue = alpha }
        statusLabel.textColor = .secondaryLabelColor
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 8, y: (h - 32) / 2, width: 32, height: 32)
        let statusWidth: CGFloat = statusLabel.stringValue.isEmpty ? 0 : 96
        let textY = (h - 18) / 2
        // intrinsicContentSize は描画時の余白を含まず必ず省略表示になるため、cellSize を使う
        let appWidth = min(ceil(appLabel.cell?.cellSize.width ?? 0), 180)
        appLabel.frame = NSRect(x: 48, y: textY, width: appWidth, height: 18)
        let titleX = 48 + appWidth + 10
        titleLabel.frame = NSRect(x: titleX, y: textY, width: max(0, bounds.width - titleX - statusWidth - 12), height: 18)
        statusLabel.frame = NSRect(x: bounds.width - statusWidth - 8, y: textY, width: statusWidth, height: 18)
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
}
