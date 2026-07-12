#!/bin/bash
# 一键打包 macOS 版 LinPlayer 为 .dmg（仅 Apple Silicon / arm64）。
#
# 用法：
#   Scripts/build_dmg.sh              # Release 构建 + 出 dmg
#   Scripts/build_dmg.sh --open       # 打包后自动打开 dmg
#   Scripts/build_dmg.sh --clean      # 打包后删除构建中间产物（省磁盘，下次全量重编）
#   可组合，如：Scripts/build_dmg.sh --open --clean
#
# 产物：dist/LinPlayer.dmg
# 说明：默认 ad-hoc 签名（CODE_SIGN_IDENTITY="-"），本机可直接运行；
#       分发给他人需 Developer ID 签名 + 公证（见 README / 另行接入）。

set -euo pipefail

# 解析参数
OPEN=false
CLEAN=false
for arg in "$@"; do
  case "$arg" in
    --open)  OPEN=true ;;
    --clean) CLEAN=true ;;
    *) echo "未知参数：$arg（支持 --open / --clean）" >&2; exit 2 ;;
  esac
done

# 切到仓库根目录（脚本位于 Scripts/ 下）。
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

PROJECT="LinPlayer.xcodeproj"
SCHEME="App-macOS"
APP_NAME="LinPlayer"
# 统一到单一 DerivedData 目录，避免每次构建各堆几 G。
DERIVED="$ROOT/.build/dd"
DIST="$ROOT/dist"
DMG="$DIST/$APP_NAME.dmg"

# 工程文件由 xcodegen 生成且被 gitignore；不存在则尝试生成。
if [ ! -d "$PROJECT" ]; then
  if command -v xcodegen >/dev/null 2>&1; then
    echo "▸ 生成 Xcode 工程 (xcodegen)…"
    xcodegen generate
  else
    echo "✗ 找不到 $PROJECT，且未安装 xcodegen。请先 brew install xcodegen" >&2
    exit 1
  fi
fi

echo "▸ 编译 Release ($SCHEME)…"
xcodebuild build \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  | grep -E "error:|warning: .*([Ee]rror)|BUILD (SUCCEEDED|FAILED)" || true

APP="$(/usr/bin/find "$DERIVED/Build/Products/Release" -maxdepth 1 -name "*.app" -type d | head -1)"
if [ -z "${APP:-}" ] || [ ! -d "$APP" ]; then
  echo "✗ 未找到构建产物 .app" >&2
  exit 1
fi
echo "▸ 产物：$APP"

# 组织 dmg 内容：LinPlayer.app + 指向 /Applications 的快捷方式（拖拽安装）。
STAGE="$(mktemp -d)/$APP_NAME"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p "$DIST"
rm -f "$DMG"
echo "▸ 生成 dmg…"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$(dirname "$STAGE")"

SIZE="$(du -h "$DMG" | cut -f1)"
echo "✓ 完成：$DMG ($SIZE)"

if [ "$CLEAN" = true ]; then
  echo "▸ 清理构建中间产物 ($DERIVED)…"
  rm -rf "$DERIVED"
  echo "  已释放（下次构建将全量重编）"
fi

if [ "$OPEN" = true ]; then
  open "$DMG"
fi
