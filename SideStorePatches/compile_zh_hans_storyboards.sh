#!/usr/bin/env bash
set -euo pipefail

# Compiles native zh-Hans .storyboardc and .nib bundles directly with Apple ibtool
# using SideStore source Storyboards/XIBs + SideStorePatches/zh-Hans/*.strings,
# and installs them into the built SideStore.app (with English originals moved to en.lproj).
#
# Usage: compile_zh_hans_storyboards.sh <sidestore_source_dir> <sidestore_app_dir> <zh_strings_dir>

SRC_DIR="$1"
APP_DIR="$2"
ZH_DIR="$3"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Compiling native zh-Hans Storyboards & XIBs via ibtool into $APP_DIR"
mkdir -p "$APP_DIR/en.lproj" "$APP_DIR/zh-Hans.lproj"

# Lint all .strings files first
for sfile in "$ZH_DIR"/*.strings; do
  plutil -lint "$sfile"
done

# Copy Localizable.strings into zh-Hans.lproj
cp "$ZH_DIR/Localizable.strings" "$APP_DIR/zh-Hans.lproj/Localizable.strings"

compile_ib() {
  local src_rel="$1"
  local strings_name="$2"
  local out_name="$3"
  local expect_utf8="$4"

  local src_file="$SRC_DIR/$src_rel"
  local strings_file="$ZH_DIR/$strings_name"
  local base_file="$(basename "$src_file")"
  local localized_ib="$TMP_DIR/$base_file"

  if [ ! -f "$src_file" ]; then
    echo "ERROR: Missing source IB file: $src_file" >&2
    exit 1
  fi
  if [ ! -f "$strings_file" ]; then
    echo "ERROR: Missing strings file: $strings_file" >&2
    exit 1
  fi

  # 1. Move English compiled .storyboardc/.nib out of bundle root into en.lproj
  if [ -e "$APP_DIR/$out_name" ]; then
    rm -rf "$APP_DIR/en.lproj/$out_name"
    mv "$APP_DIR/$out_name" "$APP_DIR/en.lproj/$out_name"
  fi

  # 2. Apply zh-Hans .strings onto source storyboard/xib XML via ibtool
  ibtool --strings-file "$strings_file" --write "$localized_ib" "$src_file"

  # 3. Verify ibtool actually injected our expected Simplified Chinese text into the XML
  if ! grep -q "$expect_utf8" "$localized_ib"; then
    echo "ERROR: Expected localized text '$expect_utf8' NOT found in $localized_ib after ibtool --strings-file!" >&2
    exit 1
  fi

  # 4. Compile localized storyboard/xib into native iOS .storyboardc / .nib inside zh-Hans.lproj
  rm -rf "$APP_DIR/zh-Hans.lproj/$out_name"
  ibtool \
    --compile "$APP_DIR/zh-Hans.lproj/$out_name" \
    --module SideStore \
    --auto-activate-custom-fonts \
    --target-device iphone \
    --target-device ipad \
    --minimum-deployment-target 15.0 \
    "$localized_ib"

  # 5. Forensically verify the compiled binary .nib contains the localized Chinese string (UTF-8 / UTF-16BE / UTF-16LE)
  python3 - "$APP_DIR/zh-Hans.lproj/$out_name" "$expect_utf8" <<'PYEOF'
import os, sys
target, text = sys.argv[1], sys.argv[2]
variants = [text.encode("utf-8"), text.encode("utf-16-be"), text.encode("utf-16-le")]
blob = b""
if os.path.isdir(target):
    for root, _, files in os.walk(target):
        for fn in files:
            with open(os.path.join(root, fn), "rb") as f:
                blob += f.read()
else:
    with open(target, "rb") as f:
        blob = f.read()
if not any(v in blob for v in variants):
    sys.stderr.write(f"ERROR: Compiled binary {target} does NOT contain '{text}' in UTF-8/UTF-16!\n")
    sys.exit(1)
PYEOF
  echo "  [OK] Compiled zh-Hans.lproj/$out_name (verified '$expect_utf8')"
}

compile_ib "AltStore/iOS/Main.storyboard" "Main.strings" "Main.storyboardc" "我的应用"
compile_ib "AltStore/Settings/Settings.storyboard" "Settings.strings" "Settings.storyboardc" "后台自动刷新"
compile_ib "AltStore/Authentication/Authentication.storyboard" "Authentication.strings" "Authentication.storyboardc" "欢迎使用 SideStore"
compile_ib "AltStore/Sources/Sources.storyboard" "Sources.strings" "Sources.storyboardc" "软件源"
compile_ib "AltStore/My Apps/InstalledAppsCollectionHeaderView.xib" "InstalledAppsCollectionHeaderView.strings" "InstalledAppsCollectionHeaderView.nib" "全部刷新"
compile_ib "AltStore/My Apps/UpdateCollectionViewCell.xib" "UpdateCollectionViewCell.strings" "UpdateCollectionViewCell.nib" "更新日志"
compile_ib "AltStore/Settings/AboutPatreonHeaderView.xib" "AboutPatreonHeaderView.strings" "AboutPatreonHeaderView.nib" "成为赞助者"
compile_ib "AltStore/Settings/SettingsHeaderFooterView.xib" "SettingsHeaderFooterView.strings" "SettingsHeaderFooterView.nib" "退出登录"

# Declare en + zh-Hans in SideStore Info.plist
SS_PLIST="$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete :CFBundleLocalizations' "$SS_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Add :CFBundleLocalizations array' "$SS_PLIST"
/usr/libexec/PlistBuddy -c 'Add :CFBundleLocalizations:0 string en' "$SS_PLIST"
/usr/libexec/PlistBuddy -c 'Add :CFBundleLocalizations:1 string zh-Hans' "$SS_PLIST"

echo "==> All 8 zh-Hans Storyboards/XIBs compiled and verified successfully!"
