#!/bin/bash
# GIFStash.app を dist/ に作る。
#   --install  ~/Applications へ入れて起動する
#   --zip      配布用に dist/GIFStash-<version>.zip も作る
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="GIFStash"
BUNDLE_ID="com.local.gifstash"
APP="dist/${APP_NAME}.app"
VERSION="$(tr -d '[:space:]' < VERSION)"

# CommandLineTools には SwiftUI のマクロが無いため、Xcode のツールチェーンを使う
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Apple Silicon / Intel 両対応の Universal Binary でビルドする
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf dist
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN_DIR}/${APP_NAME}" "${APP}/Contents/MacOS/${APP_NAME}"
cp icon/AppIcon.icns "${APP}/Contents/Resources/AppIcon.icns"

cat > "${APP}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# ad-hoc 署名。Apple Developer ID での署名・公証はしていない(README の「配布」を参照)
codesign --force --sign - --identifier "${BUNDLE_ID}" "${APP}"
echo "Built: ${APP}"

if [[ " $* " == *" --zip "* ]]; then
    # ditto でないと署名やシンボリックリンクが壊れることがある
    ditto -c -k --keepParent "${APP}" "dist/${APP_NAME}-${VERSION}.zip"
    echo "Zipped: dist/${APP_NAME}-${VERSION}.zip"
fi

if [[ " $* " == *" --install "* ]]; then
    mkdir -p "${HOME}/Applications"
    pkill -x "${APP_NAME}" || true
    rm -rf "${HOME}/Applications/${APP_NAME}.app"
    cp -R "${APP}" "${HOME}/Applications/"
    open "${HOME}/Applications/${APP_NAME}.app"
    echo "Installed: ~/Applications/${APP_NAME}.app"
fi
