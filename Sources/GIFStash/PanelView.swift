import SwiftUI
import ServiceManagement

/// 初めての人向けの使い方。ストックが空のときと、歯車メニューの「使い方」で出す。
struct GuideView: View {
    var onClose: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("GIF Stash の使い方").font(.headline)
                    Spacer()
                    if let onClose {
                        Button("閉じる", action: onClose)
                    }
                }
                step("square.and.arrow.down", "ためる", "ブラウザや Finder から画面の右端やこのパネルへドラッグ&ドロップ。テキストは上の追加ボタンから。")
                step("cursorarrow.click", "コピーする", "カードをクリックしてコピー。そのまま ⌘V で貼れます。")
                step("hand.draw", "貼る", "カードを X や Discord などへ直接ドラッグしても貼れます。")
                step("contextualmenu.and.cursorarrow", "編集・削除", "カードを右クリック、またはカーソルを合わせて出るボタンから。")
                Divider()
                tip("sidebar.right", "画面の端にカーソルを当てるか画像をドラッグすると横から開きます。📌 で開いたまま固定できます。")
                tip("slider.horizontal.3", "左端・上下端のドラッグでサイズ調整。歯車の「表示場所」からメニューバーやドロワーの ON/OFF を切り替えられます。")
                tip("keyboard", "⌥⌘G でどこからでも開閉できます。")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.title3).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).font(.caption).foregroundStyle(.secondary).frame(width: 16).padding(.top, 2)
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private enum Filter: String, CaseIterable, Identifiable {
    case all = "すべて", media = "画像・動画", text = "テキスト"
    var id: String { rawValue }
}

private struct EditorState: Identifiable {
    let id = UUID()
    var itemID: UUID?
    var text = ""
    var source = ""
}

/// 歯車メニューから呼ぶ操作(実体は AppDelegate)
struct SettingsActions {
    var openFolder: () -> Void = {}
    var changeFolder: () -> Void = {}
    var resetFolder: () -> Void = {}
    var onDrawerChanged: () -> Void = {}
    var onPinChanged: () -> Void = {}
    var quit: () -> Void = {}
}

struct PanelView: View {
    @ObservedObject var store: Store
    @ObservedObject var drawer: DrawerConfig
    var onClose: () -> Void
    var settings = SettingsActions()
    @State private var showGuide = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var editor: EditorState?
    @State private var toast: Notice?

    private var visible: [Item] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.items.filter { item in
            switch filter {
            case .all: break
            case .media: if item.isText { return false }
            case .text: if !item.isText { return false }
            }
            guard !q.isEmpty else { return true }
            return [item.name, item.text, item.source, item.sourceURL].compactMap { $0 }.contains { $0.lowercased().contains(q) }
        }
    }

    var body: some View {
        ZStack {
            if showGuide {
                GuideView(onClose: { showGuide = false })
                    .background(Color(nsColor: .windowBackgroundColor))
            } else {
                VStack(spacing: 0) {
                    header
                    content
                }
            }
            if editor != nil { editorOverlay }
        }
        .frame(minWidth: 230, maxWidth: .infinity, minHeight: 340, maxHeight: .infinity)
        .overlay(alignment: .bottom) { toastView }
        .onReceive(store.$notice) { n in
            guard let n else { return }
            toast = n
            // 失敗は自動で消さない(クリックで閉じる)。成功だけ時間で消す
            if !n.isError {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { if toast == n { toast = nil } }
            }
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            store.post("ログイン時の起動を変更できません: \(error.localizedDescription)", isError: true)
        }
        // 失敗や、システム設定で承認待ちの場合もあるので、実際の状態を読み直す
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: ヘッダー

    private var header: some View {
        VStack(spacing: 7) {
            // 1段目: タイトル・件数（左） / ピン留め・設定・閉じる（右端から最短距離）
            HStack(spacing: 8) {
                Text("GIF Stash")
                    .font(.system(size: 13, weight: .bold))
                Text("\(visible.count) 件")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                Spacer()
                if drawer.edge != .off {
                    Button {
                        drawer.isPinned.toggle()
                        settings.onPinChanged()
                    } label: {
                        Image(systemName: drawer.isPinned ? "pin.fill" : "pin")
                            .foregroundStyle(drawer.isPinned ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(drawer.isPinned ? "ピン留め中（常に表示）" : "ピン留めして開いたままにする")
                }
                Menu {
                    Text("保存先: " + store.root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    Button("保存先を変更…", action: settings.changeFolder)
                    if store.isCustomRoot { Button("保存先を標準に戻す", action: settings.resetFolder) }
                    Button("ストックフォルダを開く", action: settings.openFolder)
                    Divider()
                    Menu("表示場所") {
                        Toggle("メニューバーアイコンを表示", isOn: Binding(
                            get: { drawer.showMenuBarIcon },
                            set: {
                                drawer.showMenuBarIcon = $0
                                settings.onDrawerChanged()
                            }
                        ))
                        .disabled(drawer.edge == .off)
                        Divider()
                        Text("画面端ドロワー")
                        ForEach(DrawerEdge.allCases) { edge in
                            Button {
                                drawer.edge = edge
                                settings.onDrawerChanged()
                            } label: {
                                if drawer.edge == edge {
                                    Label(edge.title, systemImage: "checkmark")
                                } else {
                                    Text(edge.title)
                                }
                            }
                        }
                        if drawer.edge != .off {
                            Divider()
                            ForEach(HandleStyle.allCases) { style in
                                Button {
                                    drawer.handleStyle = style
                                    settings.onDrawerChanged()
                                } label: {
                                    if drawer.handleStyle == style {
                                        Label(style.title, systemImage: "checkmark")
                                    } else {
                                        Text(style.title)
                                    }
                                }
                            }
                            Divider()
                            Button("サイズを標準に戻す") {
                                drawer.width = DrawerConfig.defaultWidth
                                drawer.height = DrawerConfig.defaultHeight
                                settings.onDrawerChanged()
                            }
                        }
                    }
                    Button("使い方") { showGuide.toggle() }
                    Toggle("ログイン時に起動", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                    Divider()
                    Button("GIF Stash を終了", action: settings.quit)
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("設定")
                if drawer.edge != .off {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("閉じる（Esc / ⌥⌘G）")
                }
            }
            // 2段目: 広い検索欄 + テキスト追加 / クリップボード貼付
            HStack(spacing: 6) {
                TextField("絞り込み…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Button { editor = EditorState() } label: { Image(systemName: "text.badge.plus") }
                    .help("テキストを追加")
                Button { pasteFromClipboard() } label: { Image(systemName: "doc.on.clipboard") }
                    .help("クリップボードから追加")
            }
            // 3段目: 種類フィルタ
            Picker("", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: 一覧

    private var content: some View {
        let media = visible.filter { !$0.isText }
        let texts = visible.filter(\.isText)
        return Group {
            if store.items.isEmpty {
                GuideView()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if !media.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 6)], spacing: 6) {
                                ForEach(media) { item in
                                    MediaCard(item: item, store: store, onCopy: { copy(item) }, onDelete: { store.delete(item) })
                                }
                            }
                        }
                        ForEach(texts) { item in
                            TextCard(item: item, store: store, onCopy: { copy(item) },
                                     onBody: { finishCopy(Clipboard.copyBody(item)) },
                                     onEdit: { editor = EditorState(itemID: item.id, text: item.text ?? "", source: item.source ?? "") },
                                     onDelete: { store.delete(item) })
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 12)
                }
            }
        }
    }

    // MARK: 操作

    private func copy(_ item: Item) { finishCopy(Clipboard.copy(item, store: store)) }

    /// コピー後はピン留め OFF ならパネルを閉じて直前のアプリへ戻す（すぐ ⌘V できる）
    private func finishCopy(_ message: String) {
        store.post(message)
        if !drawer.isPinned {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onClose() }
        }
    }

    private func pasteFromClipboard() {
        let payload = Payload.read(from: .general)
        Task {
            let s = await Importer.run(payload, store: store)
            store.post(s.isEmpty ? "クリップボードに取り込めるものがありません" : s.message, isError: s.added + s.duplicates == 0)
        }
    }

    // MARK: テキストエディタ

    private var editorOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).onTapGesture { editor = nil }
            VStack(alignment: .leading, spacing: 8) {
                Text(editor?.itemID == nil ? "テキストを追加" : "テキストを編集").font(.headline)
                TextEditor(text: Binding(get: { editor?.text ?? "" }, set: { editor?.text = $0 }))
                    .font(.body).frame(height: 140)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                TextField("出典・発言者(任意)", text: Binding(get: { editor?.source ?? "" }, set: { editor?.source = $0 }))
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("キャンセル") { editor = nil }.keyboardShortcut(.cancelAction)
                    Button("保存") { saveEditor() }.keyboardShortcut(.defaultAction)
                        .disabled((editor?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(14).frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 12)
        }
    }

    private func saveEditor() {
        guard let e = editor else { return }
        do {
            if let id = e.itemID {
                try store.updateText(id: id, text: e.text, source: e.source)
                store.post("更新しました")
            } else {
                let r = try store.addText(e.text, source: e.source)
                store.post(r.duplicate ? "同じ本文が保存済みです" : "追加しました")
            }
            editor = nil
        } catch {
            store.post(error.localizedDescription, isError: true)
        }
    }

    @ViewBuilder private var toastView: some View {
        if let toast {
            Text(toast.text)
                .font(.callout).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(toast.isError ? Color.red : Color.black.opacity(0.8), in: Capsule())
                .padding(.bottom, 12)
                .transition(.opacity)
                .onTapGesture { self.toast = nil }
        }
    }
}

// MARK: カード

private struct MediaCard: View {
    let item: Item
    let store: Store
    let onCopy: () -> Void
    let onDelete: () -> Void
    @State private var hover = false
    @State private var thumb: NSImage?

    var body: some View {
        let url = store.fileURL(item)
        ZStack {
            Color.secondary.opacity(0.15)
            if hover && item.kind == .gif {
                AnimatedImage(url: url).allowsHitTesting(false)
            } else if let thumb {
                Image(nsImage: thumb).resizable().scaledToFit()
            }
            DragSource(writer: { store.pasteboardWriter(for: item) }, image: { thumb }, onClick: onCopy, menu: {
                var m = [CardMenuEntry(title: "コピー", action: onCopy)]
                if item.sourceURL != nil { m.append(.init(title: "元 URL をコピー") { store.post(Clipboard.copyURL(item)) }) }
                m.append(.init(title: "Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
                m += [.separator, .init(title: "削除", action: onDelete)]
                return m
            }, onHover: { hover = $0 })
            VStack {
                HStack(alignment: .top) {
                    Text(badge).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 4).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                    Spacer()
                    if hover {
                        Button(action: onDelete) { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.white, .black.opacity(0.6)).help("削除")
                    }
                }
                Spacer()
                if item.kind == .video {
                    Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.white.opacity(0.9)).shadow(radius: 2)
                    Spacer()
                }
            }
            .padding(4)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onHover { hover = $0 }
        .task(id: item.id) { thumb = await Thumbnails.load(url, kind: item.kind) }
        .help(item.name)
    }

    private var badge: String {
        switch item.kind {
        case .gif: return "GIF"
        case .video: return "VIDEO"
        default: return (item.filename as NSString?)?.pathExtension.uppercased() ?? "IMG"
        }
    }
}

private struct TextCard: View {
    let item: Item
    let store: Store
    let onCopy: () -> Void
    let onBody: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.text ?? "").lineLimit(5).frame(maxWidth: .infinity, alignment: .leading)
            if let s = item.source, !s.isEmpty {
                Text("— \(s)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(hover ? 0.22 : 0.13), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) { Rectangle().fill(Color.accentColor).frame(width: 3).clipShape(RoundedRectangle(cornerRadius: 2)) }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onHover { hover = $0 }
        .overlay {
            DragSource(writer: { store.pasteboardWriter(for: item) },
                       image: { NSImage(systemSymbolName: "text.quote", accessibilityDescription: nil) },
                       onClick: onCopy,
                       menu: {
                           [.init(title: "コピー", action: onCopy), .init(title: "本文だけコピー", action: onBody),
                            .init(title: "編集", action: onEdit), .separator, .init(title: "削除", action: onDelete)]
                       },
                       onHover: { hover = $0 })
        }
        // メニューに気づけるよう、ホバー中は編集・削除も見える場所に出す(ドラッグ元より前面)
        .overlay(alignment: .topTrailing) {
            if hover {
                HStack(spacing: 6) {
                    Button(action: onEdit) { Image(systemName: "pencil") }.help("編集")
                    Button(action: onDelete) { Image(systemName: "trash") }.help("削除")
                }
                .buttonStyle(.borderless)
                .padding(6)
            }
        }
    }
}
