#!/usr/bin/env bash
# 在 macOS 上编出「未签名」的 .ipa（给玩家自签用）。
set -euo pipefail

cd "$(dirname "$0")"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "✗ 这个脚本只能在 macOS 上跑（需要 Xcode 的 iphoneos SDK）。"
  exit 1
fi

command -v xcodegen >/dev/null 2>&1 || {
  echo "✗ 没装 XcodeGen。先执行：brew install xcodegen"
  exit 1
}

if [[ ! -f "PokemonWorld/Game/index.html" ]]; then
  echo "✗ 缺 PokemonWorld/Game/index.html"
  exit 1
fi

echo "→ 生成 Xcode 工程"
xcodegen generate --spec project.yml

echo "→ 编译（不签名）"
rm -rf build
xcodebuild \
  -project PokemonWorld.xcodeproj \
  -target PokemonWorld \
  -configuration Release \
  -sdk iphoneos \
  SYMROOT="$PWD/build" \
  OBJROOT="$PWD/build/obj" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  ONLY_ACTIVE_ARCH=NO \
  build

APP="build/Release-iphoneos/PokemonWorld.app"
if [[ ! -d "$APP" ]]; then
  echo "✗ 没找到 $APP"
  exit 1
fi

echo "→ 打包 unsigned ipa"
rm -rf build/Payload build/PokemonWorld-unsigned.ipa
mkdir -p build/Payload
cp -R "$APP" build/Payload/
(cd build && zip -qry PokemonWorld-unsigned.ipa Payload)

SIZE=$(du -h build/PokemonWorld-unsigned.ipa | cut -f1)
echo "✓ build/PokemonWorld-unsigned.ipa  ($SIZE)"
