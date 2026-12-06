#!/bin/zsh
set -euo pipefail

# 精简版：不含第三方光标主题核心、内置主题包与光标应用助手。
ROOT="${0:A:h}"
APP="$ROOT/build/XSpace.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -import-objc-header "$ROOT/Sources/XSpace-Bridging-Header.h" \
    -framework SystemConfiguration \
    "$ROOT"/Sources/*.swift -o "$APP/Contents/MacOS/XSpace"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Assets/XSpace.icns" "$APP/Contents/Resources/XSpace.icns"
cp "$ROOT/Assets/default-wallpaper.jpg" "$APP/Contents/Resources/default-wallpaper.jpg"
cp "$ROOT/Resources/7zz" "$APP/Contents/Resources/7zz"
chmod +x "$APP/Contents/Resources/7zz"
mkdir -p "$APP/Contents/Resources/sevenzip"
cp "$ROOT"/Assets/sevenzip/*.png "$APP/Contents/Resources/sevenzip/"
cp "$ROOT"/Assets/sevenzip/*.ico "$APP/Contents/Resources/sevenzip/"
mkdir -p "$APP/Contents/Resources/FileIcons"
cp "$ROOT"/Assets/FileIcons/*.png "$APP/Contents/Resources/FileIcons/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 7-Zip 弹窗的独立 Dock 图标助手：独立进程才能在 Dock 中单独出现一个 7-Zip 图标
HELPER_SRC="$ROOT/Helper/SevenZipDock"
HELPER="$APP/Contents/Resources/SevenZipDock.app"
mkdir -p "$HELPER/Contents/MacOS" "$HELPER/Contents/Resources"
swiftc -O "$HELPER_SRC/main.swift" -o "$HELPER/Contents/MacOS/SevenZipDock"
# 必须保证助手可执行，否则 NSWorkspace.open 会报“应用程序 SevenZipDock 无法打开”
chmod +x "$HELPER/Contents/MacOS/SevenZipDock"
cp "$HELPER_SRC/Info.plist" "$HELPER/Contents/Info.plist"
cp "$ROOT/Assets/FileIcons/7z.png" "$HELPER/Contents/Resources/SevenZipDock.png"
printf 'APPL????' > "$HELPER/Contents/PkgInfo"

# 看图助手：移植 LumaView v1.3.6 核心，独立进程才能在 Dock 中单独出现图标
VIEWER_SRC="$ROOT/Helper/XSpaceImageViewer"
VIEWER="$APP/Contents/Resources/XSpaceImageViewer.app"
mkdir -p "$VIEWER/Contents/MacOS" "$VIEWER/Contents/Resources"
swiftc -O -parse-as-library "$VIEWER_SRC"/Sources/*.swift -o "$VIEWER/Contents/MacOS/XSpaceImageViewer"
chmod +x "$VIEWER/Contents/MacOS/XSpaceImageViewer"
cp "$VIEWER_SRC/Info.plist" "$VIEWER/Contents/Info.plist"
cp "$ROOT/Assets/LumaView.icns" "$VIEWER/Contents/Resources/LumaView.icns"
cp "$VIEWER_SRC/LICENSE-LumaView.txt" "$VIEWER/Contents/Resources/LICENSE-LumaView.txt"
printf 'APPL????' > "$VIEWER/Contents/PkgInfo"

# 分别签名，避免 --deep 把 .cstemp 临时文件封进清单导致 "sealed resource is missing"
rm -rf "$HELPER/Contents/_CodeSignature" "$VIEWER/Contents/_CodeSignature" "$APP/Contents/_CodeSignature"
rm -f "$APP/Contents/MacOS/XSpace.cstemp" "$HELPER/Contents/MacOS/SevenZipDock.cstemp" "$VIEWER/Contents/MacOS/XSpaceImageViewer.cstemp"
codesign --force --sign - "$HELPER" >/dev/null 2>&1 || true
codesign --force --sign - "$VIEWER" >/dev/null 2>&1 || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "$APP"
