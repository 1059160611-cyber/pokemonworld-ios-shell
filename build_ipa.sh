#!/usr/bin/env bash
# 在 macOS 上编出「未签名」的 .ipa（给玩家自签用）。
#
#   bash ios-shell/build_ipa.sh            # 出 ios-shell/build/PokemonWorld-unsigned.ipa
#
# 需要：Xcode（命令行工具就行）+ XcodeGen（brew install xcodegen）。
# 这一步不需要 Apple 开发者账号：CODE_SIGNING_ALLOWED=NO 编出裸 .app，
# 再手工装进 Payload/ 压成 ipa，玩家用自己的 Apple ID 通过 Sideloadly /
# AltStore / ESign 重签安装（详见 docs/ios-shell-selfsign.md）。
set -euo pipefail

cd "$(dirname "$0")"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "✗ 这个脚本只能在 macOS 上跑（需要 Xcode 的 iphoneos SDK）。"
  echo "  Windows/Linux 上请用 GitHub Actions：.github/workflows/ios-unsigned-ipa.yml"
  exit 1
fi

command -v xcodegen >/dev/null 2>&1 || {
  echo "✗ 没装 XcodeGen。先执行：brew install xcodegen"
  exit 1
}

if [[ ! -f "PokemonWorld/Game/index.html" ]]; then
  echo "✗ 缺 PokemonWorld/Game/index.html"
  echo "  先在项目根跑：python tools/make_ios_shell.py"
  exit 1
fi

echo "→ 校验存档源（固定端口，禁止 file:// 兜底）"
grep -q 'static let fixedPort: UInt16 = 47821' PokemonWorld/LocalHTTPServer.swift || {
  echo "✗ LocalHTTPServer 缺固定端口 47821：随机端口会让 localStorage 每次换 origin，退出即丢档"
  exit 1
}
grep -q 'NWListener(using: params, on: fixed)' PokemonWorld/LocalHTTPServer.swift || {
  echo "✗ LocalHTTPServer 没有把固定端口传给 NWListener"
  exit 1
}
if grep -q 'loadFileURL' PokemonWorld/GameViewController.swift; then
  echo "✗ GameViewController 又出现了 file:// 兜底：file:// 下 localStorage 会丢，必须删掉"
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
  echo "  编译产物位置可能不同，看上面 xcodebuild 的输出里 '.app' 在哪。"
  exit 1
fi

echo "→ 打包 unsigned ipa"
rm -rf build/Payload build/PokemonWorld-unsigned.ipa
mkdir -p build/Payload
cp -R "$APP" build/Payload/
(cd build && zip -qry PokemonWorld-unsigned.ipa Payload)

SIZE=$(du -h build/PokemonWorld-unsigned.ipa | cut -f1)
echo "✓ ios-shell/build/PokemonWorld-unsigned.ipa  ($SIZE)"
echo "  下一步：把这个 ipa 交给玩家，用 Sideloadly / AltStore 自签安装。"
