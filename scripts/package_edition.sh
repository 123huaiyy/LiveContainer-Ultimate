#!/usr/bin/env bash
set -euo pipefail

# Packages one LiveContainer 3.8.14 archive + patched SideStore 0.7.0 IPA into a final edition IPA.
# Usage: package_edition.sh <edition> <archive_path> <sidestore_ipa> <output_ipa> <dylibify_bin> <lc_repo_dir>

EDITION="$1"
ARCHIVE_PATH="$2"
SIDESTORE_IPA="$3"
OUTPUT_IPA="$4"
DYLIBIFY_BIN="$5"
LC_REPO_DIR="$6"
STIKDEBUG_IPA="${7:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SIDESTORE_ZH_DIR="$REPO_ROOT/SideStorePatches/zh-Hans"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> Packaging edition '$EDITION' into $OUTPUT_IPA"
mkdir -p "$WORK_DIR/Payload" "$WORK_DIR/ss_unpack"
cp -R "$ARCHIVE_PATH/Products/Applications/LiveContainer.app" "$WORK_DIR/Payload/LiveContainer.app"

APP_DIR="$WORK_DIR/Payload/LiveContainer.app"
PLIST="$APP_DIR/Info.plist"

# Strip StikJIT frameworks on Performance Edition and confirm zero binary linkage
if [ "$EDITION" = "performance" ]; then
  echo "==> Stripping StikJIT frameworks for Performance Edition"
  rm -rf "$APP_DIR/Frameworks/StikJIT.framework"
  rm -rf "$APP_DIR/Frameworks/StikJITHeadless.framework"
  for bin in \
    "$APP_DIR/LiveContainer" \
    "$APP_DIR/Frameworks/LiveContainerShared.framework/LiveContainerShared" \
    "$APP_DIR/PlugIns/LiveProcess.appex/LiveProcess"; do
    if otool -L "$bin" | grep -qi "StikJIT"; then
      echo "ERROR: Binary $bin unexpectedly links StikJIT in Performance Edition!" >&2
      exit 1
    fi
  done
fi

# Stamp clear LCVersionInfo preserving 3.8.14 base provenance
GIT_SHORT="$(git rev-parse --short HEAD 2>/dev/null || echo local)"
VERSION_TAG="Release (3.8.14-${EDITION}/f7965ef+${GIT_SHORT})"
/usr/libexec/PlistBuddy -c "Set :LCVersionInfo $VERSION_TAG" "$PLIST" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Add :LCVersionInfo string $VERSION_TAG" "$PLIST"

# Inject built-in SideStore Info.plist & Settings.bundle entries (matching official LiveContainer 3.8.14)
/usr/libexec/PlistBuddy -c 'Delete :ALTAppGroups' "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Add :ALTAppGroups array' "$PLIST"
/usr/libexec/PlistBuddy -c 'Add :ALTAppGroups:0 string group.com.SideStore.SideStore' "$PLIST"

/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes:2' "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes:1' "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1 dict" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1:CFBundleURLName string com.kdt.livecontainer.sidestoreurlscheme" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1:CFBundleURLSchemes array" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1:CFBundleURLSchemes:0 string sidestore" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2 dict" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2:CFBundleURLName string com.kdt.livecontainer.sidestorebackupurlscheme" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2:CFBundleURLSchemes array" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2:CFBundleURLSchemes:0 string sidestore-com.kdt.livecontainer" "$PLIST"

/usr/libexec/PlistBuddy -c 'Delete :INIntentsSupported' "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :INIntentsSupported array" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :INIntentsSupported:0 string RefreshAllIntent" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :INIntentsSupported:1 string ViewAppIntent" "$PLIST"

/usr/libexec/PlistBuddy -c 'Delete :NSUserActivityTypes' "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSUserActivityTypes array" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :NSUserActivityTypes:0 string RefreshAllIntent" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :NSUserActivityTypes:1 string ViewAppIntent" "$PLIST"

ROOT_PLIST="$APP_DIR/Settings.bundle/Root.plist"
/usr/libexec/PlistBuddy -c "Delete :PreferenceSpecifiers:3" "$ROOT_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3 dict" "$ROOT_PLIST"
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:Type string PSToggleSwitchSpecifier" "$ROOT_PLIST"
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:Title string Open SideStore" "$ROOT_PLIST"
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:Key string LCOpenSideStore" "$ROOT_PLIST"
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:DefaultValue bool false" "$ROOT_PLIST"

# Unpack patched SideStore 0.7.0 (044bd72a) and embed as SideStoreApp.framework
echo "==> Embedding patched SideStoreApp.framework"
unzip -q "$SIDESTORE_IPA" -d "$WORK_DIR/ss_unpack"
mv "$WORK_DIR/ss_unpack/Payload/SideStore.app" "$APP_DIR/Frameworks/SideStoreApp.framework"

"$DYLIBIFY_BIN" \
  "$APP_DIR/Frameworks/SideStoreApp.framework/SideStore" \
  "$APP_DIR/Frameworks/SideStoreApp.framework/SideStore.dylib"
rm -f "$APP_DIR/Frameworks/SideStoreApp.framework/SideStore"
mv "$APP_DIR/Frameworks/SideStoreApp.framework/SideStore.dylib" \
   "$APP_DIR/Frameworks/SideStoreApp.framework/SideStore"
ldid -S"" "$APP_DIR/Frameworks/SideStoreApp.framework/SideStore"
cp "$LC_REPO_DIR/.github/sidelc/LCAppInfo.plist" "$APP_DIR/Frameworks/SideStoreApp.framework/"

# Inject Simplified Chinese (zh-Hans) localization into embedded SideStoreApp.framework
if [ -d "$SIDESTORE_ZH_DIR" ]; then
  echo "==> Installing SideStore Simplified Chinese (zh-Hans) localization"
  SS_DIR="$APP_DIR/Frameworks/SideStoreApp.framework"
  SS_PLIST="$SS_DIR/Info.plist"
  mkdir -p "$SS_DIR/Base.lproj" "$SS_DIR/zh-Hans.lproj"

  for ui_res in \
    Main.storyboardc \
    Settings.storyboardc \
    Authentication.storyboardc \
    Sources.storyboardc \
    InstalledAppsCollectionHeaderView.nib \
    UpdateCollectionViewCell.nib; do
    if [ -e "$SS_DIR/$ui_res" ]; then
      mv "$SS_DIR/$ui_res" "$SS_DIR/Base.lproj/$ui_res"
    fi
  done

  cp "$SIDESTORE_ZH_DIR"/*.strings "$SS_DIR/zh-Hans.lproj/"
  for sfile in "$SS_DIR/zh-Hans.lproj"/*.strings; do
    plutil -lint "$sfile"
  done

  /usr/libexec/PlistBuddy -c 'Delete :CFBundleLocalizations' "$SS_PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c 'Add :CFBundleLocalizations array' "$SS_PLIST"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleLocalizations:0 string en' "$SS_PLIST"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleLocalizations:1 string zh-Hans' "$SS_PLIST"
fi

# Copy SideStore Intents & AppIntents metadata
cp "$APP_DIR/Frameworks/SideStoreApp.framework/Intents.intentdefinition" "$APP_DIR/"
cp "$APP_DIR/Frameworks/SideStoreApp.framework/ViewApp.intentdefinition" "$APP_DIR/"
cp -R "$APP_DIR/Frameworks/SideStoreApp.framework/Metadata.appintents" "$APP_DIR/Metadata.appintents"
sed -i '' 's/9SideStore20RefreshAllAppsIntentV/16SideStoreSupport20RefreshAllAppsIntentV/g' \
  "$APP_DIR/Metadata.appintents/extract.actionsdata"
sed -i '' 's/9SideStore26RefreshAllAppsWidgetIntentV/16SideStoreSupport26RefreshAllAppsWidgetIntentV/g' \
  "$APP_DIR/Metadata.appintents/extract.actionsdata"

# Move & rename AltWidgetExtension -> LiveWidgetExtension (no extra App IDs beyond original 4 extensions)
mv "$APP_DIR/Frameworks/SideStoreApp.framework/PlugIns/AltWidgetExtension.appex" \
   "$APP_DIR/PlugIns/LiveWidgetExtension.appex"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.kdt.livecontainer.LiveWidget" \
  "$APP_DIR/PlugIns/LiveWidgetExtension.appex/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable LiveWidgetExtension" \
  "$APP_DIR/PlugIns/LiveWidgetExtension.appex/Info.plist"
mv "$APP_DIR/PlugIns/LiveWidgetExtension.appex/AltWidgetExtension" \
   "$APP_DIR/PlugIns/LiveWidgetExtension.appex/LiveWidgetExtension"
ldid -S"$LC_REPO_DIR/.github/sidelc/LiveWidgetExtension_adhoc.xml" \
  "$APP_DIR/PlugIns/LiveWidgetExtension.appex/LiveWidgetExtension"

# Embed full StikDebug 3.2.2 as StikDebugApp.framework on Ultimate editions (0 extra App IDs)
if [ "$EDITION" != "performance" ] && [ -n "$STIKDEBUG_IPA" ] && [ -f "$STIKDEBUG_IPA" ]; then
  echo "==> Embedding StikDebug 3.2.2 as StikDebugApp.framework"
  mkdir -p "$WORK_DIR/sd_unpack"
  unzip -q "$STIKDEBUG_IPA" -d "$WORK_DIR/sd_unpack"
  mv "$WORK_DIR/sd_unpack/Payload/StikDebug.app" "$APP_DIR/Frameworks/StikDebugApp.framework"

  "$DYLIBIFY_BIN" \
    "$APP_DIR/Frameworks/StikDebugApp.framework/StikDebug" \
    "$APP_DIR/Frameworks/StikDebugApp.framework/StikDebug.dylib"
  rm -f "$APP_DIR/Frameworks/StikDebugApp.framework/StikDebug"
  mv "$APP_DIR/Frameworks/StikDebugApp.framework/StikDebug.dylib" \
     "$APP_DIR/Frameworks/StikDebugApp.framework/StikDebug"
  ldid -S"" "$APP_DIR/Frameworks/StikDebugApp.framework/StikDebug"
  cp "$LC_REPO_DIR/.github/stikdebug/LCAppInfo.plist" "$APP_DIR/Frameworks/StikDebugApp.framework/"
fi

# Package final IPA
mkdir -p "$(dirname "$OUTPUT_IPA")"
ABS_OUT="$(cd "$(dirname "$OUTPUT_IPA")" && pwd)/$(basename "$OUTPUT_IPA")"
rm -f "$ABS_OUT"
(cd "$WORK_DIR" && zip -qr "$ABS_OUT" Payload -x "._*" -x ".DS_Store" -x "__MACOSX")
echo "==> Created $ABS_OUT ($(du -h "$ABS_OUT" | awk '{print $1}'))"
