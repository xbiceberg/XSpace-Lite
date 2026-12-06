#!/bin/bash
# 精简版本地打包：只生成 DMG，不访问 GitHub、不安装、不推送。
set -uo pipefail
cd "$(dirname "$0")"

VERSION="${1:-1.6.1}"
TAG="lite-${VERSION}"
APP="build/XSpace.app"
DMG="dist/XSpace-Lite-${VERSION}-macos-arm64.dmg"
STAGE="$(mktemp -d)/stage"

[ -d "$APP" ] || { echo "缺少 $APP，请先执行 ./build.sh"; exit 1; }

echo "==> 打包本地 DMG"
mkdir -p dist "$STAGE"
cp -R "$APP" "$STAGE/"
ln -sfn /Applications "$STAGE/Applications"
rm -f "$DMG"
diskutil image create from "$STAGE" --format UDZO --volumeName "XSpace Lite $VERSION" "$DMG" >/dev/null 2>&1
[ -f "$DMG" ] || { echo "DMG 创建失败"; exit 1; }
if ! hdiutil verify "$DMG" >/dev/null 2>&1; then
  echo "DMG 校验失败，已中止"; exit 1
fi
rm -rf "$(dirname "$STAGE")"
echo "    $(basename "$DMG")  $(stat -f "%z" "$DMG") 字节，校验通过"
echo "完成：$PWD/$DMG"
