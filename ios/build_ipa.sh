#!/bin/bash
# 在 macOS（已安装 Xcode / 命令行工具）上把 ios/WashpayerLoop 编译成 IPA
# 用法：bash ios/build_ipa.sh [输出 ipa 路径]
# 原理：xcrun --sdk iphoneos swiftc 直接编译 arm64 可执行文件 → 组装 Payload/*.app
#       → ad-hoc codesign → zip 成 .ipa（未签名，可再用 TrollStore / Sideloadly / 爱思助手 重签）
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="WashpayerLoop"
SRC="$HERE/WashpayerLoop"
OUT="${1:-$HERE/out/WashpayerLoop-v1.2-unsigned.ipa}"
MIN_IOS="14.0"
BUILD="$HERE/build/ipa"
APP="$BUILD/Payload/$APP_NAME.app"

command -v xcrun >/dev/null 2>&1 || { echo "ERROR: 需要 macOS + Xcode（找不到 xcrun）"; exit 1; }

echo "== 1/5 生成图标"
python3 "$HERE/gen_icons.py"

echo "== 2/5 编译 arm64 可执行文件"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
rm -rf "$BUILD"
mkdir -p "$APP"
SWIFT_FILES=("$SRC"/*.swift)
echo "   sources: ${SWIFT_FILES[*]}"
xcrun --sdk iphoneos swiftc \
  -target "arm64-apple-ios${MIN_IOS}" \
  -sdk "$SDK" \
  -O \
  -module-name "$APP_NAME" \
  -o "$APP/$APP_NAME" \
  "${SWIFT_FILES[@]}"

echo "== 3/5 组装 .app"
cp "$SRC/Info.plist" "$APP/Info.plist"
cp "$SRC"/Icons/AppIcon60x60@*.png "$APP/"
chmod 755 "$APP/$APP_NAME"
file "$APP/$APP_NAME" || true

echo "== 4/5 ad-hoc 签名"
if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || true
  codesign -dv "$APP" 2>&1 | head -5 || true
fi

echo "== 5/5 打包 IPA"
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
(cd "$BUILD" && zip -qry "$OUT" Payload)
echo "OK -> $OUT"
ls -lh "$OUT"
