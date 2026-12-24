# GIF Stash

[English](README.en.md)

気に入った GIF・画像・動画・テキスト(語録・名言)を画面端のサイドパネルやメニューバーにためておき、Discord や X など
どのアプリへも **クリックでコピー**、または **ドラッグで貼り付け** できる Mac アプリです。

<p align="center"><img src="docs/panel.png" alt="GIF Stash のパネル" width="380"></p>

- 画面の右端（または左端）にカーソルを当てる・画像をドラッグするだけで横からスライドして開きます（📌 で固定表示・幅/高さのリサイズも可能）
- メニューバーアイコンと画面端ドロワーは、歯車の「表示場所」からそれぞれ ON/OFF できます（Dock には出ません `LSUIElement`）
- 保存はすべてローカル。ネットワークに送るデータはありません(リンクのドラッグ取り込み時の、そのリンク先への取得だけ)
- GIF は GIF のまま(動いたまま)貼れます
- Apple Silicon / Intel 両対応（Universal Binary）、依存ライブラリなし（Swift + SwiftUI + AppKit だけ）

## Chrome 拡張版

ブラウザの中でためたいときは、姉妹版の [GIF Stash for Chrome](https://github.com/fatcorn753/gif-stash-chrome) があります。
右クリックで保存でき、バックアップはこのアプリと互いに読み込めます。

## インストール

### リリースから入れる

1. [Releases](../../releases) から `GIFStash-<version>.zip` をダウンロードして展開する
2. `GIFStash.app` を `/Applications`(または `~/Applications`)へ移す
3. 初回だけ、署名の確認で止まります(下の「配布について」を参照)。次のコマンドで解除できます

   ```bash
   xattr -dr com.apple.quarantine /Applications/GIFStash.app
   ```

### ソースからビルドする

必要なもの: macOS 14 以降、Xcode(コマンドラインツールだけでは SwiftUI のマクロが使えず、ビルドできません)

```bash
git clone https://github.com/fatcorn753/GIFStash.git
cd GIFStash
./scripts/build.sh --install   # ~/Applications/GIFStash.app に入れて起動
```

## 使い方

初回起動時にパネルが開き、空の状態で使い方が出ます。

| やりたいこと | 操作 |
| --- | --- |
| パネルを開閉 | 画面の右端にカーソルを当てる（または画像をドラッグ）、メニューバーのアイコン、**⌥⌘G** |
| 常に開いたままにする | パネル右上の **📌** ボタン（ピン留め）。左端・上下端のドラッグで幅・高さも調整可能 |
| 表示場所の切り替え | パネル右上の歯車 →「表示場所」から、メニューバーアイコンの ON/OFF や画面端ドロワー（右端 / 左端 / オフ）を切り替え |
| ためる | Finder・ブラウザ・Discord などから、画面右端・パネル・メニューバーアイコンへドラッグ&ドロップ |
| クリップボードから足す | パネルの 📋 ボタン |
| テキストを足す | パネルのテキスト追加ボタン、またはテキストをドロップ。出典は編集で付けられます |
| コピーする | カードをクリック → そのまま ⌘V |
| 貼る | カードを Discord などへ直接ドラッグ |
| 編集・削除 | カードを右クリック、またはカーソルを合わせると出るボタン |
| 保存先・ログイン時の起動 | パネル右上の歯車 |

ブラウザ上の画像をドラッグしたときは、元の URL から GIF・動画をそのまま取得します
(表示用に変換された静止画ではなく、元のファイルを保存するためです)。

## 保存先

標準は `~/Library/Application Support/GIFStash/` です。

```
GIFStash/
├── index.json      一覧(名前・種類・ハッシュ・出典など)
└── files/<UUID>.<拡張子>
```

歯車メニューの「保存先を変更…」で、Downloads など好きな場所へ移せます。選んだフォルダの中に `GIFStash/` を
作って使い、既存データは移動するか選べます。同じ中身(SHA-256)・同じ本文は重複して保存しません。

## 制限

- 1 件あたり 200MB まで
- 画像・GIF・動画のみ(音声は保存しません)
- Discord などの側にも上限があります(無料アカウントの動画はおよそ 10MB 前後)

## 配布について

このアプリは **Apple Developer ID で署名・公証していません**(ad-hoc 署名のみ)。そのため、ダウンロードして
開くと macOS に止められます。上の `xattr` で解除するか、システム設定 →「プライバシーとセキュリティ」の
「このまま開く」から許可してください。ソースを読んでからビルドして使うこともできます(依存ライブラリがなく、
通信するのはリンクのドラッグ取り込み時だけです)。

## 開発

```bash
swift test                     # Xcode のツールチェーンが必要: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./scripts/build.sh             # dist/GIFStash.app
./scripts/build.sh --zip       # 配布用 zip も作る
```

構成と、はまりやすい点は [CONTRIBUTING.md](CONTRIBUTING.md) にまとめています。

## ライセンス

[MIT](LICENSE)
