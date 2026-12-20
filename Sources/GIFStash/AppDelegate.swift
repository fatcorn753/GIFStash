import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
enum Entry {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// ドロップを受けるビュー。ステータスアイコン上と、パネル全体の両方で使う。
final class DropView: NSView {
    var onDrop: ((Payload) -> Void)?
    var onHover: ((Bool) -> Void)?
    /// ステータスアイコン上でだけ true。クリックは下のボタンへ通し、ドラッグ中だけ自分が受ける。
    /// パネル全体を包む側で true にすると、中のカードのクリック・ドラッグが全部効かなくなる。
    var passClicksThrough = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Payload.dragTypes)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard passClicksThrough else { return super.hitTest(point) }
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp: return nil
        default: return super.hitTest(point)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onHover?(true)
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { onHover?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { onHover?(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onHover?(false)
        var payload = Payload.read(from: sender.draggingPasteboard)
        payload.startReceivingPromises()   // ドロップの処理の最中でないと始められない
        onDrop?(payload)
        return true
    }
}

/// ポップオーバーの中身。SwiftUI のホスティングビューを DropView で包み、パネル全体をドロップ先にする。
final class PanelController: NSViewController {
    private let hosting: NSHostingView<PanelView>
    private let onDrop: (Payload) -> Void

    init(store: Store, onClose: @escaping () -> Void, settings: SettingsActions, onDrop: @escaping (Payload) -> Void) {
        hosting = NSHostingView(rootView: PanelView(store: store, onClose: onClose, settings: settings))
        self.onDrop = onDrop
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let drop = DropView(frame: NSRect(x: 0, y: 0, width: 420, height: 560))
        drop.onDrop = onDrop
        hosting.frame = drop.bounds
        hosting.autoresizingMask = [.width, .height]
        drop.addSubview(hosting)
        view = drop
        preferredContentSize = NSSize(width: 420, height: 560)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store: Store = {
        // GIFSTASH_DIR は動作確認用の保存先切り替え
        let dir = ProcessInfo.processInfo.environment["GIFSTASH_DIR"].map { URL(fileURLWithPath: $0) }
        return Store(root: dir)
    }()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var hotKey: HotKey?
    private var lastPopoverClose = Date.distantPast
    private var unseenError: Notice?
    private let normalIcon = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: "GIF Stash")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = normalIcon
            button.target = self
            button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            let drop = DropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.passClicksThrough = true
            drop.onDrop = { [weak self] in self?.handleDrop($0, fromIcon: true) }
            drop.onHover = { [weak button, weak self] on in button?.image = on ? NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: nil) : self?.restIcon }
            button.addSubview(drop)
        }

        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = PanelController(
            store: store,
            onClose: { [weak self] in self?.popover.performClose(nil) },
            settings: SettingsActions(
                openFolder: { [weak self] in self?.openFolder() },
                // ダイアログはポップオーバーを閉じてから出す(開いたままだと隠れる・閉じられる)
                changeFolder: { [weak self] in self?.popover.performClose(nil); DispatchQueue.main.async { self?.changeFolder() } },
                resetFolder: { [weak self] in self?.popover.performClose(nil); DispatchQueue.main.async { self?.resetFolder() } },
                quit: { NSApp.terminate(nil) }),
            onDrop: { [weak self] in self?.handleDrop($0, fromIcon: false) })

        // ⌥⌘G でどのアプリからでもパネルを開閉
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_G), modifiers: UInt32(cmdKey | optionKey)) { [weak self] in
            self?.togglePopover()
        }
        // 初回起動: メニューバーにしか出ないアプリなので、パネルを開いて場所と使い方を見せる
        if !UserDefaults.standard.bool(forKey: "didShowWelcome") {
            UserDefaults.standard.set(true, forKey: "didShowWelcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                if self?.popover.isShown == false { self?.togglePopover() }
            }
        }
        // `open GIFStash.app --args --show` で起動直後にパネルを出す(動作確認用)
        if CommandLine.arguments.contains("--show") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.togglePopover() }
        }
    }

    /// Finder の「このアプリで開く」や `open -a GIFStash file.gif` で取り込む
    func application(_ application: NSApplication, open urls: [URL]) {
        var p = Payload()
        p.files = urls.filter(\.isFileURL)
        handleDrop(p, fromIcon: true)
    }

    private func handleDrop(_ payload: Payload, fromIcon: Bool) {
        Task {
            let s = await Importer.run(payload, store: store)
            guard !s.isEmpty else { return }
            let failed = s.added + s.duplicates == 0
            store.post(s.message, isError: failed)
            guard !popover.isShown else { return }
            // パネルが閉じていると通知が見えないので、アイコンで知らせる。
            // 失敗はパネルを開くまで警告アイコンのまま残す(時間で消すと見逃す)
            if failed {
                unseenError = store.notice
                statusItem.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "取り込みに失敗")
            } else {
                flashIcon()
            }
        }
    }

    /// 失敗が未確認なら警告アイコン、それ以外は通常アイコン
    private var restIcon: NSImage? {
        unseenError == nil ? normalIcon : NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "取り込みに失敗")
    }

    private func flashIcon() {
        statusItem.button?.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            self?.statusItem.button?.image = self?.restIcon
        }
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePopover()
        }
    }

    func popoverDidClose(_ notification: Notification) { lastPopoverClose = Date() }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if Date().timeIntervalSince(lastPopoverClose) < 0.3 {
            // アイコンのクリックで transient が先に閉じたあと、同じクリックで開き直さない
            return
        } else if let button = statusItem.button {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            if let e = unseenError {
                // 閉じている間の失敗を、開いたときに改めて出す
                unseenError = nil
                statusItem.button?.image = normalIcon
                DispatchQueue.main.async { [weak self] in self?.store.post(e.text, isError: true) }
            }
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let location = menu.addItem(withTitle: "保存先: \(store.root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))", action: nil, keyEquivalent: "")
        location.isEnabled = false
        menu.addItem(withTitle: "ストックフォルダを開く", action: #selector(openFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "保存先を変更…", action: #selector(changeFolder), keyEquivalent: "").target = self
        if store.isCustomRoot {
            menu.addItem(withTitle: "保存先を標準に戻す", action: #selector(resetFolder), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "GIF Stash を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openFolder() { NSWorkspace.shared.open(store.root) }

    @objc private func resetFolder() { move(to: Store.defaultRoot) }

    @objc private func changeFolder() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "ここに保存"
        panel.message = "保存先のフォルダを選んでください。この中に「GIFStash」フォルダを作って保存します。"
        panel.directoryURL = store.root.deletingLastPathComponent()
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        // すでにストックのフォルダ(GIFStash という名前、または index.json がある)ならそのまま使い、
        // そうでなければ中に GIFStash を作る。Downloads の直下へファイルを散らかさないため。
        let isStash = chosen.lastPathComponent == "GIFStash"
            || FileManager.default.fileExists(atPath: chosen.appendingPathComponent("index.json").path)
        move(to: isStash ? chosen : chosen.appendingPathComponent("GIFStash"))
    }

    private func move(to target: URL) {
        let hasData = FileManager.default.fileExists(atPath: target.appendingPathComponent("index.json").path)
        var moveExisting = false
        if !store.items.isEmpty && !hasData {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "今の \(store.items.count) 件を新しい保存先へ移動しますか?"
            alert.informativeText = "移動しない場合、今のデータは元の場所に残り、新しい保存先は空から始まります。"
            alert.addButton(withTitle: "移動する")
            alert.addButton(withTitle: "移動しない")
            alert.addButton(withTitle: "キャンセル")
            switch alert.runModal() {
            case .alertFirstButtonReturn: moveExisting = true
            case .alertSecondButtonReturn: moveExisting = false
            default: return
            }
        }
        do {
            try store.relocate(to: target, moveExisting: moveExisting)
            store.post("保存先を変更しました")
        } catch {
            store.post("保存先を変更できません: \(error.localizedDescription)", isError: true)
        }
    }
}

final class HotKey {
    private var ref: EventHotKeyRef?
    private static var action: (() -> Void)?

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4749_4653), id: 1) // "GIFS"
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}
