#!/bin/bash
# FFmpegKit 的二进制框架在嵌入后会让 Xcode 26 的产品 Validate / 真机安装失败，原因有三：
#   1) libshaderc_combined 的 CFBundleIdentifier 含下划线（所有平台）；
#   2) macOS 切片是扁平（iOS 风格）框架，而原生 macOS 要求版本化结构
#      （Versions/A/Resources/Info.plist + Current 符号链接）；
#   3) 上述修改会让框架原有的代码签名失效——真机/分发安装时逐个校验框架签名会被拒，
#      因此修改后必须用 App 的签名身份重新签名（开发签名场景）。
#
# SwiftPM 的二进制框架在目标自身构建阶段之前就被嵌入且已签名，因此本脚本作为 postBuildScript，
# 在框架已拷进 .app、Validate/安装之前，原地修正并重签 .app 内嵌框架。
# 需 ENABLE_USER_SCRIPT_SANDBOXING=NO。
set -u

FRAMEWORKS_DIR="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
[ -d "$FRAMEWORKS_DIR" ] || { echo "No embedded Frameworks dir ($FRAMEWORKS_DIR) — skip"; exit 0; }

is_macos=0
[ "${PLATFORM_NAME:-}" = "macosx" ] && is_macos=1

# 重签：仅在启用代码签名时执行。优先用解析后的身份，否则回退到 ad-hoc。
resign() {
  local target="$1"
  [ "${CODE_SIGNING_ALLOWED:-YES}" = "NO" ] && return 0
  local id="${EXPANDED_CODE_SIGN_IDENTITY:-}"
  [ -z "$id" ] && id="-"
  codesign --force --sign "$id" --timestamp=none "$target" >/dev/null 2>&1 \
    || echo "warn: codesign failed for $(basename "$target")"
}

restructured=0
idfixed=0
resigned=0

for fw in "$FRAMEWORKS_DIR"/*.framework; do
  [ -d "$fw" ] || continue
  name="$(basename "$fw" .framework)"
  changed=0

  # 1) macOS：把扁平框架重构为版本化结构。
  if [ "$is_macos" = "1" ] && [ ! -d "$fw/Versions" ]; then
    ( cd "$fw" || exit 0
      chmod -R u+w . 2>/dev/null || true
      mkdir -p Versions/A/Resources
      [ -f "$name" ]    && mv "$name" Versions/A/
      [ -f Info.plist ] && mv Info.plist Versions/A/Resources/
      [ -d Headers ]    && mv Headers Versions/A/
      [ -d Modules ]    && mv Modules Versions/A/
      [ -d Resources ] && [ ! -L Resources ] && { cp -R Resources/. Versions/A/Resources/ 2>/dev/null; rm -rf Resources; }
      rm -rf _CodeSignature
      ln -sfh A Versions/Current
      ln -sfh "Versions/Current/$name" "$name"
      ln -sfh Versions/Current/Resources Resources
      [ -d Versions/A/Headers ] && ln -sfh Versions/Current/Headers Headers
      [ -d Versions/A/Modules ] && ln -sfh Versions/Current/Modules Modules
    )
    restructured=$((restructured + 1))
    changed=1
  fi

  # 2) 所有平台：修正含下划线的 CFBundleIdentifier。
  if [ "$is_macos" = "1" ]; then
    plist="$fw/Versions/A/Resources/Info.plist"
  else
    plist="$fw/Info.plist"
  fi
  if [ -f "$plist" ]; then
    bid=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$plist" 2>/dev/null) || bid=""
    case "$bid" in
      *_*)
        chmod u+w "$plist" 2>/dev/null || true
        /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${bid//_/-}" "$plist" 2>/dev/null \
          && { idfixed=$((idfixed + 1)); changed=1; }
        ;;
    esac
  fi

  # 3) 改过的框架需重新签名，否则真机/分发安装会因签名失效被拒。
  if [ "$changed" = "1" ]; then
    resign "$fw" && resigned=$((resigned + 1))
  fi
done

echo "FFmpegKit fixups: restructured=$restructured, bundleIdFixed=$idfixed, resigned=$resigned."
exit 0
