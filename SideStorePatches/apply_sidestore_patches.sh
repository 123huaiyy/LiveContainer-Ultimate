#!/usr/bin/env bash
set -euo pipefail

# Clones exact LiveContainer/SideStore@6c257acf + submodules (SideSign@752d1ef6)
# and applies our source-level memory entitlement retention & tiered fallback patches.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${1:-SideStore-patched}"
SIDESTORE_COMMIT="6c257acf15ef95a47759aaf4ff73819d5305d03a"
EXPECTED_SIDESIGN_COMMIT="752d1ef602aa792a432ffa1e71646dc1ecf7363c"

rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR"

echo "==> Cloning LiveContainer/SideStore @ $SIDESTORE_COMMIT"
git -C "$TARGET_DIR" init -q
git -C "$TARGET_DIR" remote add origin https://github.com/LiveContainer/SideStore.git
git -C "$TARGET_DIR" fetch --depth=1 origin "$SIDESTORE_COMMIT"
git -C "$TARGET_DIR" checkout -q FETCH_HEAD

echo "==> Initializing submodules (shallow)"
git -C "$TARGET_DIR" submodule update --init --recursive --depth=1

ACTUAL_SIDESIGN="$(git -C "$TARGET_DIR/Dependencies/SideSign" rev-parse HEAD)"
echo "==> SideSign HEAD: $ACTUAL_SIDESIGN"
if [ "$ACTUAL_SIDESIGN" != "$EXPECTED_SIDESIGN_COMMIT" ]; then
  echo "ERROR: Expected SideSign commit $EXPECTED_SIDESIGN_COMMIT, got $ACTUAL_SIDESIGN" >&2
  exit 1
fi

echo "==> Applying SideSign memory entitlement retention patch"
git -C "$TARGET_DIR/Dependencies/SideSign" apply --check "$SCRIPT_DIR/sidesign-752d1ef6-keep-memory-entitlements.patch"
git -C "$TARGET_DIR/Dependencies/SideSign" apply "$SCRIPT_DIR/sidesign-752d1ef6-keep-memory-entitlements.patch"

echo "==> Applying SideStore tiered portal fallback & preservation patch"
git -C "$TARGET_DIR" apply --check "$SCRIPT_DIR/sidestore-044bd72a-memory-entitlement-fallback.patch"
git -C "$TARGET_DIR" apply "$SCRIPT_DIR/sidestore-044bd72a-memory-entitlement-fallback.patch"

echo "==> Applying SideStore one-tap refreshall deeplink patch"
git -C "$TARGET_DIR" apply --check "$SCRIPT_DIR/sidestore-044bd72a-refreshall-deeplink.patch"
git -C "$TARGET_DIR" apply "$SCRIPT_DIR/sidestore-044bd72a-refreshall-deeplink.patch"

echo "==> Applying SideStore zh-Hans SwiftUI localization helper patch"
git -C "$TARGET_DIR" apply --check "$SCRIPT_DIR/sidestore-044bd72a-zh-hans-swiftui.patch"
git -C "$TARGET_DIR" apply "$SCRIPT_DIR/sidestore-044bd72a-zh-hans-swiftui.patch"

echo "==> Verifying applied diffs"
git -C "$TARGET_DIR/Dependencies/SideSign" diff --stat
git -C "$TARGET_DIR" diff --stat

echo "==> SideStore patched successfully at $TARGET_DIR"
