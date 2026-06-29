#!/bin/bash
#
# build.sh — 编译并打包 RazerMenuBar.app(纯命令行,无需 Xcode 工程)
# Build and bundle RazerMenuBar.app from the command line (no Xcode project).
#
# 流程 / steps:
#   1. clang 编译 C 引擎 + librazermacos 的两个依赖源 → .o
#   2. swiftc 编译 Swift(经桥接头调用 C)+ 链接 .o → 可执行
#   3. 组装 .app bundle + Info.plist
#   4. ad-hoc 代码签名(本地够用;每次重编 cdhash 变,可能需重新授权输入监控)
#
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/src"
# librazermacos 的报文构造 + CRC 源(已 vendor 进仓库,GPLv2,见 vendor/)。
# Vendored librazermacos report-builder + CRC sources (GPLv2, see vendor/).
LIBINC="$HERE/vendor/librazermacos"
LIBLIB="$HERE/vendor/librazermacos"
BUILD="$HERE/build"
# 直接安装到 /Applications(用户要求)/ install straight into /Applications.
APP="/Applications/RazerMenuBar.app"

ARCH="arm64"
TARGET="arm64-apple-macos11"
MIN="-mmacosx-version-min=11.0"

rm -rf "$BUILD" "$APP"
mkdir -p "$BUILD"

echo "==> [1/4] 编译 C 引擎 / compiling C engine"
clang -arch "$ARCH" $MIN -O2 -I "$SRC" -I "$LIBINC" \
    -c "$SRC/razer_engine.c"        -o "$BUILD/razer_engine.o"
clang -arch "$ARCH" $MIN -O2 -I "$LIBINC" \
    -c "$LIBLIB/razercommon.c"      -o "$BUILD/razercommon.o"
clang -arch "$ARCH" $MIN -O2 -I "$LIBINC" \
    -c "$LIBLIB/razerchromacommon.c" -o "$BUILD/razerchromacommon.o"

echo "==> [2/4] 编译 + 链接 Swift / compiling + linking Swift"
swiftc -target "$TARGET" -O \
    -import-objc-header "$SRC/Bridging.h" \
    -I "$SRC" \
    "$SRC"/*.swift \
    "$BUILD/razer_engine.o" "$BUILD/razercommon.o" "$BUILD/razerchromacommon.o" \
    -framework Cocoa -framework IOKit -framework CoreGraphics \
    -o "$BUILD/RazerMenuBar"

echo "==> [3/4] 组装 .app / assembling app bundle"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/RazerMenuBar" "$APP/Contents/MacOS/RazerMenuBar"
cp "$HERE/Info.plist"    "$APP/Contents/Info.plist"
# App 图标 / app icon (regenerate with: swift assets/make_logo.swift && iconutil …)
if [ -f "$HERE/assets/AppIcon.icns" ]; then
    cp "$HERE/assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "==> [4/4] 代码签名(稳定自签名证书,授权可跨重编持久)/ codesign"
# 用稳定自签名身份签名,使 TCC"输入监控"授权跨重编持久;不再用 ad-hoc。
# Sign with a stable self-signed identity so the TCC Input Monitoring grant
# survives rebuilds (ad-hoc cdhash changes each build and loses the grant).
# 用系统 codesign;PATH 里可能被 anaconda 的假 codesign(sigtool)抢占。
SIGN_ID="RazerMenuBar Dev"
/usr/bin/codesign --force --sign "$SIGN_ID" --identifier com.rhc.razermenubar "$APP"

echo ""
echo "✅ 完成 / done: $APP"
echo "   首次运行需在 系统设置 → 隐私与安全性 → 输入监控 勾选 RazerMenuBar 并重启 App。"
echo "   First run: grant Input Monitoring in System Settings, then relaunch."
