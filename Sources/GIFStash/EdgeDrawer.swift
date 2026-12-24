import AppKit
import SwiftUI

extension NSView {
    /// ホバー検知用の NSTrackingArea を重複なく再登録する共通ヘルパー。
    func resetHoverTrackingArea() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }
}

enum DrawerEdge: String, CaseIterable, Identifiable {
    case right, left, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .right: return "右端"
        case .left:  return "左端"
        case .off:   return "オフ（メニューバーのみ）"
        }
    }
}

enum HandleStyle: String, CaseIterable, Identifiable {
    case subtle, invisible
    var id: String { rawValue }
    var title: String {
        switch self {
        case .subtle:    return "うっすら表示（おすすめ）"
        case .invisible: return "完全透明（触れたときだけ反応）"
        }
    }
}

@MainActor
final class DrawerConfig: ObservableObject {
    private enum Key {
        static let edge = "drawerEdge"
        static let style = "drawerHandleStyle"
        static let pinned = "drawerPinned"
        static let width = "drawerWidth"
        static let height = "drawerHeight"
        static let showMenuBarIcon = "showMenuBarIcon"
    }

    static let minWidth: CGFloat = 240
    static let maxWidth: CGFloat = 560
    static let defaultWidth: CGFloat = 360

    static let minHeight: CGFloat = 360
    static let maxHeight: CGFloat = 960
    static let defaultHeight: CGFloat = 620

    @Published var edge: DrawerEdge {
        didSet { UserDefaults.standard.set(edge.rawValue, forKey: Key.edge) }
    }
    @Published var handleStyle: HandleStyle {
        didSet { UserDefaults.standard.set(handleStyle.rawValue, forKey: Key.style) }
    }
    @Published var isPinned: Bool {
        didSet { UserDefaults.standard.set(isPinned, forKey: Key.pinned) }
    }
    @Published var width: CGFloat {
        didSet { UserDefaults.standard.set(Double(width), forKey: Key.width) }
    }
    @Published var height: CGFloat {
        didSet { UserDefaults.standard.set(Double(height), forKey: Key.height) }
    }
    @Published var showMenuBarIcon: Bool {
        didSet { UserDefaults.standard.set(showMenuBarIcon, forKey: Key.showMenuBarIcon) }
    }

    init() {
        let rawEdge = UserDefaults.standard.string(forKey: Key.edge) ?? DrawerEdge.right.rawValue
        let initialEdge = DrawerEdge(rawValue: rawEdge) ?? .right
        self.edge = initialEdge
        let rawStyle = UserDefaults.standard.string(forKey: Key.style) ?? HandleStyle.subtle.rawValue
        self.handleStyle = HandleStyle(rawValue: rawStyle) ?? .subtle
        self.isPinned = UserDefaults.standard.bool(forKey: Key.pinned)
        let savedW = UserDefaults.standard.double(forKey: Key.width)
        self.width = savedW > 0 ? min(max(CGFloat(savedW), Self.minWidth), Self.maxWidth) : Self.defaultWidth
        let savedH = UserDefaults.standard.double(forKey: Key.height)
        self.height = savedH > 0 ? min(max(CGFloat(savedH), Self.minHeight), Self.maxHeight) : Self.defaultHeight
        let savedMenu = UserDefaults.standard.object(forKey: Key.showMenuBarIcon) as? Bool ?? true
        // 両方オフで開けなくなるのを防ぐ
        self.showMenuBarIcon = (initialEdge == .off) ? true : savedMenu
    }
}

/// 画面端に貼り付く極細ハンドルビュー。通常ホバーは誤爆防止のため遅延、ドラッグ中ホバーは即座に開く。
private final class EdgeHandleView: NSView {
    var edge: DrawerEdge = .right { didSet { needsDisplay = true } }
    var style: HandleStyle = .subtle { didSet { needsDisplay = true } }
    var onHoverStart: (() -> Void)?
    var onHoverEnd: (() -> Void)?
    var onTriggerImmediate: (() -> Void)?
    var onDrop: ((Payload) -> Void)?
    private var isHovered = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Payload.dragTypes)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        resetHoverTrackingArea()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHoverStart?()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHoverEnd?()
    }

    override func mouseDown(with event: NSEvent) {
        onTriggerImmediate?()
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { false }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isHovered = true
        DispatchQueue.main.async { [weak self] in self?.onTriggerImmediate?() }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isHovered = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHovered = false
        onDrop?(Payload.from(draggingInfo: sender))
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()

        guard style == .subtle || isHovered else { return }

        let pillW: CGFloat = isHovered ? 6 : 4.5
        let pillH: CGFloat = min(bounds.height - 20, isHovered ? 108 : 96)
        let x: CGFloat = (edge == .right) ? (bounds.width - pillW - 1.5) : 1.5
        let y: CGFloat = (bounds.height - pillH) / 2
        let rect = NSRect(x: x, y: y, width: pillW, height: pillH)
        let path = NSBezierPath(roundedRect: rect, xRadius: pillW / 2, yRadius: pillW / 2)

        let alpha: CGFloat = isHovered ? 0.72 : 0.30
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        path.fill()
    }
}

/// フォーカスを奪わずに前面表示でき、検索欄クリック時にはキー入力も受けられるフローティングパネル。
/// 画面外へのスライドイン／スライドアウト時に macOS が座標を強制補正してジャンプするのを防ぐため constrainFrameRect を素通しにする。
private final class DrawerPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// ドロワー本体コンテナ。重いリアルタイム背面ぼかし（NSVisualEffectView）を避け、ソリッドな背景色にしてドラッグ中の描画を軽く保つ。
private final class DrawerContainerView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        updateColors()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        resetHoverTrackingArea()
    }

    override func mouseEntered(with event: NSEvent) { onMouseEntered?() }
    override func mouseExited(with event: NSEvent) { onMouseExited?() }
}

/// SwiftUI の再描画を一切起こさずに表示できる超軽量な AppKit ドロップオーバーレイ。
private final class DropHighlightView: NSView {
    private let borderLayer = CAShapeLayer()
    private let label = NSTextField(labelWithString: "ここにドロップして保存")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
        layer?.cornerRadius = 10

        borderLayer.fillColor = nil
        borderLayer.strokeColor = NSColor.controlAccentColor.cgColor
        borderLayer.lineWidth = 2.5
        borderLayer.lineDashPattern = [7, 5]
        layer?.addSublayer(borderLayer)

        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .controlAccentColor
        label.alignment = .center
        label.wantsLayer = true
        label.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95).cgColor
        label.layer?.cornerRadius = 8
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.widthAnchor.constraint(greaterThanOrEqualToConstant: 196),
            label.heightAnchor.constraint(equalToConstant: 36),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let inset = bounds.insetBy(dx: 10, dy: 10)
        borderLayer.frame = bounds
        borderLayer.path = CGPath(roundedRect: inset, cornerWidth: 10, cornerHeight: 10, transform: nil)
    }
}

/// ドロワーの端（幅・高さ）をドラッグしてリサイズする透明グリップ。
private final class DrawerResizeGripView: NSView {
    enum Axis { case horizontal, vertical }
    let axis: Axis
    var onDrag: ((CGFloat) -> Void)?
    var onEnd: (() -> Void)?
    private var lastPos: CGFloat = 0

    init(axis: Axis, frame: NSRect) {
        self.axis = axis
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: axis == .horizontal ? .resizeLeftRight : .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        lastPos = (axis == .horizontal) ? NSEvent.mouseLocation.x : NSEvent.mouseLocation.y
    }

    override func mouseDragged(with event: NSEvent) {
        let now = (axis == .horizontal) ? NSEvent.mouseLocation.x : NSEvent.mouseLocation.y
        let delta = now - lastPos
        lastPos = now
        onDrag?(delta)
    }

    override func mouseUp(with event: NSEvent) {
        onEnd?()
    }
}

/// 画面端のハンドルとスライドインするドロワーパネルを管理するコントローラ。
@MainActor
final class EdgeDrawerController {
    private let config: DrawerConfig
    private let edgeMargin: CGFloat = 10
    private let handleHitWidth: CGFloat = 10
    private let handleHeight: CGFloat = 140
    private let gripThickness: CGFloat = 6

    private let handleWindow: NSPanel
    private let handleView: EdgeHandleView
    private let drawerWindow: DrawerPanel
    private let sideGrip: DrawerResizeGripView
    private let topGrip: DrawerResizeGripView
    private let bottomGrip: DrawerResizeGripView
    private let dropHighlight: DropHighlightView
    private var liveWidth: CGFloat
    private var liveHeight: CGFloat
    private var animationID = 0
    private var hoverOpenTimer: Timer?
    private var autoCloseTimer: Timer?
    private var outsidePollTimer: Timer?
    private var screenObserver: NSObjectProtocol?

    private(set) var isShown = false
    var onOpen: (() -> Void)?
    var onDropOnHandle: ((Payload) -> Void)?

    init(config: DrawerConfig, contentViewController: NSViewController) {
        self.config = config
        self.liveWidth = config.width
        self.liveHeight = config.height

        // 1. 画面端ハンドルウィンドウ
        handleView = EdgeHandleView(frame: NSRect(x: 0, y: 0, width: handleHitWidth, height: handleHeight))
        handleWindow = NSPanel(
            contentRect: handleView.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        handleWindow.isOpaque = false
        handleWindow.backgroundColor = .clear
        handleWindow.hasShadow = false
        handleWindow.level = .floating
        handleWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        handleWindow.contentView = handleView

        // 2. スライドインドロワーウィンドウ（軽量なソリッド背景＋角丸）
        let container = DrawerContainerView(frame: NSRect(x: 0, y: 0, width: config.width, height: config.height))
        let content = contentViewController.view
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        sideGrip = DrawerResizeGripView(axis: .horizontal, frame: .zero)
        topGrip = DrawerResizeGripView(axis: .vertical, frame: .zero)
        bottomGrip = DrawerResizeGripView(axis: .vertical, frame: .zero)
        dropHighlight = DropHighlightView(frame: container.bounds)
        dropHighlight.autoresizingMask = [.width, .height]
        container.addSubview(dropHighlight)
        container.addSubview(sideGrip)
        container.addSubview(topGrip)
        container.addSubview(bottomGrip)

        drawerWindow = DrawerPanel(
            contentRect: NSRect(x: 0, y: 0, width: config.width, height: config.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        drawerWindow.isOpaque = false
        drawerWindow.backgroundColor = .clear
        drawerWindow.hasShadow = true
        drawerWindow.minSize = NSSize(width: DrawerConfig.minWidth, height: DrawerConfig.minHeight)
        drawerWindow.maxSize = NSSize(width: DrawerConfig.maxWidth, height: DrawerConfig.maxHeight)
        drawerWindow.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        drawerWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        drawerWindow.contentView = container
        drawerWindow.isMovableByWindowBackground = false
        drawerWindow.onCancel = { [weak self] in self?.hide() }

        container.onMouseEntered = { [weak self] in self?.cancelAutoClose() }
        container.onMouseExited = { [weak self] in self?.scheduleAutoClose() }

        sideGrip.onDrag = { [weak self] delta in self?.applyWidthResize(delta: delta) }
        sideGrip.onEnd = { [weak self] in self?.commitResize() }
        topGrip.onDrag = { [weak self] delta in self?.applyHeightResize(delta: delta) }
        topGrip.onEnd = { [weak self] in self?.commitResize() }
        bottomGrip.onDrag = { [weak self] delta in self?.applyHeightResize(delta: -delta) }
        bottomGrip.onEnd = { [weak self] in self?.commitResize() }

        handleView.onHoverStart = { [weak self] in self?.scheduleHoverOpen() }
        handleView.onHoverEnd = { [weak self] in self?.cancelHoverOpen() }
        handleView.onTriggerImmediate = { [weak self] in self?.show() }
        handleView.onDrop = { [weak self] payload in self?.onDropOnHandle?(payload) }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.syncLayout() }
        }

        syncLayout()
    }

    deinit {
        if let obs = screenObserver { NotificationCenter.default.removeObserver(obs) }
    }

    func syncLayout() {
        liveWidth = config.width
        liveHeight = config.height
        handleView.edge = config.edge
        handleView.style = config.handleStyle

        guard config.edge != .off, let screen = targetScreen else {
            handleWindow.orderOut(nil)
            if isShown { hide(animated: false) }
            return
        }

        let vf = screen.visibleFrame
        let hx: CGFloat = (config.edge == .right) ? (vf.maxX - handleHitWidth) : vf.minX
        let hy: CGFloat = vf.midY - handleHeight / 2
        handleWindow.setFrame(NSRect(x: hx, y: hy, width: handleHitWidth, height: handleHeight), display: true)

        if isShown {
            handleWindow.ignoresMouseEvents = true
            handleWindow.alphaValue = 0
            drawerWindow.setFrame(shownFrame(on: screen), display: true)
            layoutResizeGrips()
            if config.isPinned { stopMouseWatch() } else { startMouseWatch() }
        } else {
            handleWindow.ignoresMouseEvents = false
            handleWindow.alphaValue = 1
            handleWindow.orderFrontRegardless()
        }
    }

    private func layoutResizeGrips() {
        guard let cv = drawerWindow.contentView else { return }
        let b = cv.bounds
        let sx: CGFloat = (config.edge == .right) ? 0 : (b.width - gripThickness)
        sideGrip.frame = NSRect(x: sx, y: gripThickness, width: gripThickness, height: max(0, b.height - gripThickness * 2))
        sideGrip.autoresizingMask = (config.edge == .right) ? [.height, .maxXMargin] : [.height, .minXMargin]

        topGrip.frame = NSRect(x: gripThickness, y: b.height - gripThickness, width: max(0, b.width - gripThickness * 2), height: gripThickness)
        topGrip.autoresizingMask = [.width, .minYMargin]

        bottomGrip.frame = NSRect(x: gripThickness, y: 0, width: max(0, b.width - gripThickness * 2), height: gripThickness)
        bottomGrip.autoresizingMask = [.width, .maxYMargin]
    }

    private func applyWidthResize(delta: CGFloat) {
        guard isShown, let screen = targetScreen else { return }
        let change = (config.edge == .right) ? -delta : delta
        let clamped = min(max(liveWidth + change, DrawerConfig.minWidth), DrawerConfig.maxWidth)
        guard abs(clamped - liveWidth) >= 0.5 else { return }
        liveWidth = clamped
        drawerWindow.setFrame(shownFrame(on: screen), display: false)
        layoutResizeGrips()
    }

    private func applyHeightResize(delta: CGFloat) {
        guard isShown, let screen = targetScreen else { return }
        // 中央基準なので片側ドラッグに追従するよう 2 倍で伸縮
        let maxH = min(DrawerConfig.maxHeight, screen.visibleFrame.height - 20)
        let clamped = min(max(liveHeight + delta * 2, DrawerConfig.minHeight), maxH)
        guard abs(clamped - liveHeight) >= 0.5 else { return }
        liveHeight = clamped
        drawerWindow.setFrame(shownFrame(on: screen), display: false)
        layoutResizeGrips()
    }

    private func commitResize() {
        if abs(config.width - liveWidth) >= 0.5 { config.width = liveWidth }
        if abs(config.height - liveHeight) >= 0.5 { config.height = liveHeight }
        for g in [sideGrip, topGrip, bottomGrip] { drawerWindow.invalidateCursorRects(for: g) }
    }

    func toggle() {
        isShown ? hide() : show()
    }

    func show() {
        cancelHoverOpen()
        guard config.edge != .off, let screen = targetScreen else { return }
        if isShown {
            drawerWindow.orderFrontRegardless()
            return
        }
        isShown = true
        animationID += 1
        let myID = animationID
        // ドロワー表示中はハンドルがドラッグやホバーと干渉しないよう無効化（orderOut しないのでドラッグセッションが引っかからない）
        handleWindow.ignoresMouseEvents = true
        handleWindow.alphaValue = 0

        let start = hiddenFrame(on: screen)
        let end = shownFrame(on: screen)
        drawerWindow.setFrame(start, display: true)
        drawerWindow.contentView?.layoutSubtreeIfNeeded()
        layoutResizeGrips()
        drawerWindow.alphaValue = 1
        drawerWindow.orderFrontRegardless()

        // フェードせず、画面端から横スライドだけでスッと開く
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            drawerWindow.animator().setFrame(end, display: false)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.animationID == myID, self.isShown else { return }
                self.drawerWindow.setFrame(end, display: false)
            }
        })

        if !config.isPinned { startMouseWatch() }
        onOpen?()
    }

    func setDropTargeted(_ targeted: Bool) {
        if dropHighlight.isHidden == !targeted { return }
        dropHighlight.isHidden = !targeted
    }

    func hide(animated: Bool = true) {
        cancelHoverOpen()
        stopMouseWatch()
        guard isShown else { return }
        isShown = false
        dropHighlight.isHidden = true
        animationID += 1
        let myID = animationID

        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.animationID == myID, !self.isShown else { return }
            self.drawerWindow.orderOut(nil)
            if self.config.edge != .off {
                self.handleWindow.ignoresMouseEvents = false
                self.handleWindow.alphaValue = 1
                self.handleWindow.orderFrontRegardless()
            }
        }

        guard animated, let screen = targetScreen else {
            finish()
            return
        }
        let current = drawerWindow.frame
        let endX: CGFloat = (config.edge == .right) ? screen.visibleFrame.maxX : (screen.visibleFrame.minX - current.width)
        let end = NSRect(x: endX, y: current.origin.y, width: current.width, height: current.height)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            drawerWindow.animator().setFrame(end, display: false)
        }, completionHandler: {
            Task { @MainActor in finish() }
        })
    }

    func updatePinnedState() {
        if config.isPinned {
            stopMouseWatch()
            if !isShown && config.edge != .off { show() }
        } else if isShown {
            startMouseWatch()
        }
    }

    // MARK: - 座標計算

    private var targetScreen: NSScreen? {
        let loc = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(loc, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func clampedHeight(on screen: NSScreen) -> CGFloat {
        min(max(liveHeight, DrawerConfig.minHeight), screen.visibleFrame.height - 20)
    }

    private func shownFrame(on screen: NSScreen) -> NSRect {
        let vf = screen.visibleFrame
        let h = clampedHeight(on: screen)
        let w = liveWidth
        let y = vf.midY - h / 2
        let x: CGFloat = (config.edge == .right) ? (vf.maxX - w - edgeMargin) : (vf.minX + edgeMargin)
        return NSRect(x: x, y: y, width: w, height: h)
    }

    private func hiddenFrame(on screen: NSScreen) -> NSRect {
        let vf = screen.visibleFrame
        let h = clampedHeight(on: screen)
        let w = liveWidth
        let y = vf.midY - h / 2
        let x: CGFloat = (config.edge == .right) ? vf.maxX : (vf.minX - w)
        return NSRect(x: x, y: y, width: w, height: h)
    }

    // MARK: - ホバー遅延・自動閉じ

    private func scheduleHoverOpen() {
        cancelHoverOpen()
        hoverOpenTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.show() }
        }
    }

    private func cancelHoverOpen() {
        hoverOpenTimer?.invalidate()
        hoverOpenTimer = nil
    }

    private func startMouseWatch() {
        stopMouseWatch()
        let t = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkPointerOutside() }
        }
        t.tolerance = 0.1
        outsidePollTimer = t
    }

    private func stopMouseWatch() {
        cancelAutoClose()
        outsidePollTimer?.invalidate()
        outsidePollTimer = nil
    }

    private func cancelAutoClose() {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
    }

    private func scheduleAutoClose() {
        guard isShown, !config.isPinned else { return }
        if NSEvent.pressedMouseButtons != 0 { return }
        if drawerWindow.isKeyWindow && drawerWindow.firstResponder is NSTextView { return }
        guard autoCloseTimer == nil else { return }
        autoCloseTimer = Timer.scheduledTimer(withTimeInterval: 0.30, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isShown, !self.config.isPinned else { return }
                self.autoCloseTimer = nil
                if NSEvent.pressedMouseButtons != 0 { return }
                if self.drawerWindow.isKeyWindow && self.drawerWindow.firstResponder is NSTextView { return }
                let p = NSEvent.mouseLocation
                if !NSMouseInRect(p, self.drawerWindow.frame.insetBy(dx: -16, dy: -16), false) {
                    self.hide()
                }
            }
        }
    }

    private func checkPointerOutside() {
        guard isShown, !config.isPinned else {
            cancelAutoClose()
            return
        }
        if NSEvent.pressedMouseButtons != 0 { return }
        if drawerWindow.isKeyWindow && drawerWindow.firstResponder is NSTextView { return }

        let loc = NSEvent.mouseLocation
        let safeZone = drawerWindow.frame.insetBy(dx: -16, dy: -16)
        if NSMouseInRect(loc, safeZone, false) {
            cancelAutoClose()
        } else {
            scheduleAutoClose()
        }
    }
}
