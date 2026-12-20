import AppKit
import SwiftUI

/// カード全面に重ねるクリック兼ドラッグ元。
/// クリックはコピー、ドラッグは他アプリへのファイル(テキストは文字列)のドロップ。
/// SwiftUI の onDrag より、ファイル URL を AppKit のドラッグとして確実に渡せる。
struct CardMenuEntry {
    let title: String?   // nil は区切り線
    let action: () -> Void

    static let separator = CardMenuEntry(title: nil, action: {})
}

struct DragSource: NSViewRepresentable {
    let writer: () -> NSPasteboardWriting
    let image: () -> NSImage?
    let onClick: () -> Void
    var menu: () -> [CardMenuEntry] = { [] }
    /// カードの上にカーソルがあるか。全面を覆うこのビューが SwiftUI の onHover を遮るため、ここで検出する。
    var onHover: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> DragSourceView {
        let v = DragSourceView()
        sync(v)
        return v
    }

    func updateNSView(_ v: DragSourceView, context: Context) { sync(v) }

    private func sync(_ v: DragSourceView) {
        v.writer = writer
        v.image = image
        v.onClick = onClick
        v.menuEntries = menu
        v.onHover = onHover
    }
}

private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { handler() }
}

final class DragSourceView: NSView, NSDraggingSource {
    var writer: (() -> NSPasteboardWriting)?
    var image: (() -> NSImage?)?
    var onClick: (() -> Void)?
    var menuEntries: (() -> [CardMenuEntry])?
    var onHover: ((Bool) -> Void)?
    private var downPoint: NSPoint?
    private var dragging = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    /// パネルがキーでなくても最初のクリック・ドラッグから効かせる
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 右クリック(と Control+クリック)のメニュー。SwiftUI の contextMenu はこのビューに隠れて届かないため、ここで出す。
    override func rightMouseDown(with event: NSEvent) { showMenu(with: event) }

    private func showMenu(with event: NSEvent) {
        guard let entries = menuEntries?(), !entries.isEmpty else { return }
        let menu = NSMenu()
        for e in entries {
            if let title = e.title { menu.addItem(ActionMenuItem(title: title, handler: e.action)) } else { menu.addItem(.separator()) }
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return showMenu(with: event) }
        downPoint = event.locationInWindow
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let start = downPoint,
              hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4,
              let writer else { return }
        dragging = true
        let img = image?() ?? NSImage(systemSymbolName: "doc", accessibilityDescription: nil) ?? NSImage()
        let scale = min(1, 96 / max(img.size.width, img.size.height, 1))
        let size = NSSize(width: img.size.width * scale, height: img.size.height * scale)
        let p = convert(event.locationInWindow, from: nil)
        let item = NSDraggingItem(pasteboardWriter: writer())
        item.setDraggingFrame(NSRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), contents: img)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging { onClick?() }
        downPoint = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}
