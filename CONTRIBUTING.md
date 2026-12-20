# 開発ガイド

## セットアップ

macOS 14 以降と Xcode が必要です。コマンドラインツールだけだと SwiftUI のマクロが無くてビルドに失敗するため、
`scripts/build.sh` は `DEVELOPER_DIR` を Xcode.app へ向けます。`swift test` など直接 `swift` を呼ぶときは自分で指定してください。

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test                       # ロジックのテスト
./scripts/build.sh --install     # ビルドして ~/Applications に入れ、起動する
./scripts/build.sh --zip         # 配布用 zip (dist/GIFStash-<version>.zip)
```

動作確認で自分のデータを触りたくないときは、環境変数 `GIFSTASH_DIR` で保存先を切り替えられます(この場合、保存先の設定は書き込みません)。
`open GIFStash.app --args --show` で起動直後にパネルを開けます。

## 構成

`Sources/GIFStash/` の各ファイルの役割です。

| ファイル | 役割 |
| --- | --- |
| `AppDelegate.swift` | ステータスアイコン、ポップオーバー、アイコンへのドロップ、⌥⌘G(Carbon のホットキー) |
| `PanelView.swift` | 一覧・検索・テキスト編集・使い方・歯車メニューの SwiftUI |
| `DragSource.swift` | カードのクリック/ドラッグ/右クリック/ホバーを受ける `NSView`(`NSDraggingSource`) |
| `Store.swift` / `Item.swift` | 保存・読み込み・重複排除・保存先の移動 |
| `Importer.swift` | ドロップ・貼り付けの取り込み。順序はファイル → Web URL → 画像データ → テキスト |
| `Clipboard.swift` | 他アプリへ貼るためのコピー |
| `Media.swift` | 先頭バイトでの形式判定(拡張子と Content-Type は信用しない) |
| `Thumbnails.swift` | サムネイル生成、ホバー中の GIF 再生 |

ロジック(`Store`・`Importer`・`Sniffer`)は UI から切り離してあり、`Tests/` でテストしています。
UI 周り(`AppDelegate`・`PanelView`・`DragSource`)は自動テストがなく、実機で確かめる必要があります。

## はまりやすい点

- **全面を覆う `NSView` はクリックを奪う**: カードの上には `DragSource`(`NSView`)を重ねています。これがマウスイベントを受けるので、
  SwiftUI 側の `contextMenu` と `onHover` は届きません。右クリックのメニューとホバー検出は `DragSource` 自身が持っています。
- **アイコンのドロップ先と、パネル全体のドロップ先は別**: どちらも `DropView` です。ステータスアイコン上のものだけ
  `passClicksThrough = true` にして、クリックを下のボタンへ通します。パネル全体を包むものでこれを有効にすると、パネル内のクリックとドラッグが全部効かなくなります。
- **合成イベントでは再現しないバグがある**: `hitTest` が `NSApp.currentEvent` を見ているため、アプリ内から `sendEvent` で送った
  イベントでは再現しません。マウス操作まわりを直したら、実際にクリック・ドラッグして確かめてください。
- **Chrome の Clipboard API と違い、ここでは GIF をファイルとしてコピーできます**: `Clipboard.copy` はファイル URL を主にして、
  実データ(30MB 未満)を併載しています。Discord はファイル URL を見てアップロードします。
- **拡張子だけで判定しない**: 空・壊れたファイルが GIF として保存されないよう、先頭 12 バイト未満は拒否します。

## 変更するとき

- 依存ライブラリは足さない方針です(必要になったら先に Issue で相談してください)
- ロジックを変えたらテストを足してください。`swift test` と `./scripts/build.sh` が通ることが条件です(CI でも同じものを回します)
- コメントは、理由が分かりにくい箇所に書いてください。日本語でも英語でも構いません
- バージョンは `VERSION` を更新します(`Info.plist` とリリース zip の名前に使われます)
