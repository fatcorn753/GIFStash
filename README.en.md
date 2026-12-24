# GIF Stash

[日本語](README.md)

A macOS edge-drawer & menu bar app that keeps your favorite GIFs, images, videos and text snippets (quotes, catchphrases)
at hand. **Click to copy**, or **drag** them straight into Discord, X, or any other app.

<p align="center"><img src="docs/panel.png" alt="GIF Stash panel" width="380"></p>

- Slides out from the right (or left) screen edge on hover or drag-in, with 📌 pin-to-stay-open and resizable width/height
- Toggle the menu bar icon and edge drawer independently from the gear menu → "表示場所" (no Dock icon)
- Everything is stored locally. The only network access is fetching a link you drag in
- GIFs stay animated when pasted
- Universal Binary (Apple Silicon & Intel), no third-party dependencies: Swift, SwiftUI and AppKit only

## Chrome extension

There is also a sister project that lives in the browser: [GIF Stash for Chrome](https://github.com/fatcorn753/gif-stash-chrome).
Save with a right-click; its backups and this app's storage folder can import each other.

## Install

**From a release:** download `GIFStash-<version>.zip` from [Releases](../../releases), unzip it, and move
`GIFStash.app` to `/Applications`. The app is **not notarized** (ad-hoc signed only), so macOS will block the first
launch. Clear the quarantine flag once:

```bash
xattr -dr com.apple.quarantine /Applications/GIFStash.app
```

Or allow it in System Settings → Privacy & Security → "Open Anyway".

**From source:** requires macOS 14+ and Xcode (the Command Line Tools alone cannot build the SwiftUI macros).

```bash
git clone https://github.com/fatcorn753/GIFStash.git
cd GIFStash
./scripts/build.sh --install   # installs to ~/Applications and launches
```

## Usage

| Goal | How |
| --- | --- |
| Open / close the panel | Hover or drag onto the screen edge, click the menu bar icon, or press **⌥⌘G** |
| Keep open / resize | Click **📌** to pin open; drag the inner/top/bottom edges to resize width and height |
| Toggle menu bar / drawer | Gear menu → "表示場所" to turn the menu bar icon or edge drawer (right / left / off) on or off |
| Add items | Drag & drop from Finder, a browser, Discord… onto the screen edge, panel, or menu bar icon |
| Add from clipboard | The clipboard button in the panel |
| Add text | The add-text button, or drop text. Edit an item to add a source |
| Copy | Click a card, then ⌘V in the previous app |
| Paste by dragging | Drag a card into Discord etc. |
| Edit / delete | Right-click a card, or use the buttons that appear on hover |
| Storage folder, launch at login | The gear button in the panel |

Dragging an image out of a web page fetches the original GIF/video from its source URL rather than the
re-encoded still image the browser shows.

## Storage

Default: `~/Library/Application Support/GIFStash/` (`index.json` and `files/`). You can move it (for example to
Downloads) from the gear menu; a `GIFStash/` folder is created inside the folder you pick. Identical content
(SHA-256) and identical text are never stored twice.

Limits: 200 MB per item; images, GIFs and videos only (no audio).

## Development

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
./scripts/build.sh --zip
```

See [CONTRIBUTING.md](CONTRIBUTING.md) (in Japanese) for the code layout and known pitfalls.

## License

[MIT](LICENSE)
