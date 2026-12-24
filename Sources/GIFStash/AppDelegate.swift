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

    override func wantsPeriodicDraggingUpdates() -> Bool { false }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // 自アプリ内（パネル上のカード）からのドラッグではドロップ枠を出さない
        if sender.draggingSource == nil { onHover?(true) }
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { onHover?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { onHover?(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onHover?(false)
        onDrop?(Payload.from(draggingInfo: sender))
        return true
    }
}

/// ポップオーバーの中身。SwiftUI のホスティングビューを DropView で包み、パネル全体をドロップ先にする。
final class PanelController: NSViewController {
    private let hosting: NSHostingView<PanelView>
    private let onDrop: (Payload) -> Void
    private let onDragHover: (Bool) -> Void
    private let fixedPopoverSize: NSSize?

    init(store: Store, drawer: DrawerConfig, onClose: @escaping () -> Void, settings: SettingsActions, onDrop: @escaping (Payload) -> Void, onDragHover: @escaping (Bool) -> Void = { _ in }, popoverSize: NSSize? = nil) {
        hosting = NSHostingView(rootView: PanelView(store: store, drawer: drawer, onClose: onClose, settings: settings))
        // ドロワーのウィンドウサイズを NSHostingView が勝手に上書きして高さがズレるのを防ぐ
        hosting.sizingOptions = []
        self.onDrop = onDrop
        self.onDragHover = onDragHover
        self.fixedPopoverSize = popoverSize
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let initial = fixedPopoverSize ?? NSSize(width: 360, height: 620)
        let drop = DropView(frame: NSRect(origin: .zero, size: initial))
        drop.onDrop = onDrop
        drop.onHover = onDragHover
        hosting.translatesAutoresizingMaskIntoConstraints = false
        drop.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: drop.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: drop.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: drop.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: drop.bottomAnchor),
        ])
        view = drop
        if let fixedPopoverSize { preferredContentSize = fixedPopoverSize }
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
    private let drawerConfig = DrawerConfig()
    private var drawer: EdgeDrawerController!
    private var settings = SettingsActions()
    private var hotKey: HotKey?
    private var lastPopoverClose = Date.distantPast
    private var unseenError: Notice?

    private static let normalIcon = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: "GIF Stash")
    private static let dropIcon = NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: nil)
    private static let warnIcon = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "取り込みに失敗")
    private static let checkIcon = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)

    private var isPanelShown: Bool {
        popover.isShown || (drawer?.isShown ?? false)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "GIFStashStatusItem"
        statusItem.isVisible = drawerConfig.showMenuBarIcon
        if let button = statusItem.button {
            button.image = Self.normalIcon
            button.target = self
            button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            let drop = DropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.passClicksThrough = true
            drop.onDrop = { [weak self] in self?.handleDrop($0, fromIcon: true) }
            drop.onHover = { [weak button, weak self] on in button?.image = on ? Self.dropIcon : self?.restIcon }
            button.addSubview(drop)
        }

        settings = SettingsActions(
            openFolder: { [weak self] in self?.openFolder() },
            // ダイアログはパネルを閉じてから出す(開いたままだと隠れる・閉じられる)
            changeFolder: { [weak self] in self?.closePanel(); DispatchQueue.main.async { self?.changeFolder() } },
            resetFolder: { [weak self] in self?.closePanel(); DispatchQueue.main.async { self?.resetFolder() } },
            onDrawerChanged: { [weak self] in
                guard let self else { return }
                if self.drawerConfig.edge == .off && !self.drawerConfig.showMenuBarIcon {
                    self.drawerConfig.showMenuBarIcon = true
                }
                self.statusItem.isVisible = self.drawerConfig.showMenuBarIcon
                self.drawer.syncLayout()
                if self.drawerConfig.edge != .off { self.popover.contentViewController = nil }
            },
            onPinChanged: { [weak self] in self?.drawer.updatePinnedState() },
            quit: { NSApp.terminate(nil) }
        )

        popover.behavior = .transient
        popover.delegate = self

        // ポップオーバー用コントローラはドロワーがオフのときだけ遅延生成し、メモリと再描画負荷を抑える
        let drawerContent = PanelController(
            store: store,
            drawer: drawerConfig,
            onClose: { [weak self] in self?.drawer.hide() },
            settings: settings,
            onDrop: { [weak self] in self?.handleDrop($0, fromIcon: false) },
            onDragHover: { [weak self] on in self?.drawer?.setDropTargeted(on) })
        drawer = EdgeDrawerController(config: drawerConfig, contentViewController: drawerContent)
        drawer.onOpen = { [weak self] in self?.flushUnseenError() }
        drawer.onDropOnHandle = { [weak self] payload in self?.handleDrop(payload, fromIcon: false) }

        // ⌥⌘G でどのアプリからでもパネルを開閉
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_G), modifiers: UInt32(cmdKey | optionKey)) { [weak self] in
            self?.togglePanel()
        }
        // 初回起動 or ピン留め中: パネルを開いて場所と使い方を見せる
        if !UserDefaults.standard.bool(forKey: "didShowWelcome") {
            UserDefaults.standard.set(true, forKey: "didShowWelcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                if self?.isPanelShown == false { self?.togglePanel() }
            }
        } else if drawerConfig.edge != .off && drawerConfig.isPinned {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.drawer.show()
            }
        }
        // `open GIFStash.app --args --show` で起動直後にパネルを出す(動作確認用)
        if CommandLine.arguments.contains("--show") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.togglePanel() }
        }
    }

    /// 起動中にアプリアイコンをダブルクリックしたらパネルを開く（「応答しない？」と誤解されないように）
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !isPanelShown { togglePanel() }
        return true
    }

    /// Finder の「このアプリで開く」や `open -a GIFStash file.gif` で取り込む
    func application(_ application: NSApplication, open urls: [URL]) {
        var p = Payload()
        p.files = urls.filter(\.isFileURL)
        handleDrop(p, fromIcon: true)
    }

    private func handleDrop(_ payload: Payload, fromIcon: Bool) {
        // Web 画像のダウンロードなど時間がかかる場合にすぐ反応を返す
        if payload.files.isEmpty && payload.promises.isEmpty && (!payload.htmlMediaURLs.isEmpty || !payload.webURLs.isEmpty) {
            store.post("保存しています…")
        }
        Task {
            let s = await Importer.run(payload, store: store)
            guard !s.isEmpty else { return }
            let failed = s.added + s.duplicates == 0
            store.post(s.message, isError: failed)
            guard !isPanelShown else { return }
            // パネルが閉じていると通知が見えないので、アイコンで知らせる。
            // 失敗はパネルを開くまで警告アイコンのまま残す(時間で消すと見逃す)
            if failed {
                unseenError = store.notice
                statusItem.button?.image = Self.warnIcon
            } else {
                flashIcon()
            }
        }
    }

    /// 失敗が未確認なら警告アイコン、それ以外は通常アイコン
    private var restIcon: NSImage? {
        unseenError == nil ? Self.normalIcon : Self.warnIcon
    }

    private func flashIcon() {
        statusItem.button?.image = Self.checkIcon
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            self?.statusItem.button?.image = self?.restIcon
        }
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePanel()
        }
    }

    func popoverDidClose(_ notification: Notification) { lastPopoverClose = Date() }

    private func closePanel() {
        if popover.isShown { popover.performClose(nil) }
        if drawer?.isShown == true && !drawerConfig.isPinned { drawer.hide(animated: false) }
    }

    private func flushUnseenError() {
        if let e = unseenError {
            unseenError = nil
            statusItem.button?.image = Self.normalIcon
            DispatchQueue.main.async { [weak self] in self?.store.post(e.text, isError: true) }
        }
    }

    private func togglePanel() {
        if drawerConfig.edge != .off {
            if popover.isShown { popover.performClose(nil) }
            drawer.toggle()
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if Date().timeIntervalSince(lastPopoverClose) < 0.3 {
            // アイコンのクリックで transient が先に閉じたあと、同じクリックで開き直さない
            return
        } else if let button = statusItem.button {
            if popover.contentViewController == nil {
                popover.contentViewController = PanelController(
                    store: store,
                    drawer: drawerConfig,
                    onClose: { [weak self] in self?.popover.performClose(nil) },
                    settings: settings,
                    onDrop: { [weak self] in self?.handleDrop($0, fromIcon: false) },
                    popoverSize: NSSize(width: 420, height: 560))
            }
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            flushUnseenError()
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
