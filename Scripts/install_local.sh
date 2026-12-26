#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/ArchiveDesk.xcodeproj"
DERIVED="$ROOT/build/xcode"
PRODUCT="$DERIVED/Build/Products/Release/Openzip.app"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/OpenzipInstall.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

cd "$ROOT"
if [[ ! -d "$PROJECT" || "$ROOT/project.yml" -nt "$PROJECT/project.pbxproj" ]] \
    || [[ -n "$(find "$ROOT/Sources" "$ROOT/Extensions" -type f -newer "$PROJECT/project.pbxproj" -print -quit)" ]]; then
    xcodegen generate
fi

mkdir -p "$ROOT/build"
BUILD_LOG="$ROOT/build/install-xcodebuild.log"
if ! xcodebuild \
    -project "$PROJECT" \
    -scheme ArchiveDesk \
    -configuration Release \
    -derivedDataPath "$DERIVED" \
    -destination 'platform=macOS' \
    CODE_SIGNING_ALLOWED=NO \
    build > "$BUILD_LOG" 2>&1; then
    echo "xcodebuild 失败，完整日志已保留：$BUILD_LOG" >&2
    tail -n 40 "$BUILD_LOG" >&2
    exit 1
fi

# Ignore Finder/provider metadata so the staged signature stays valid when the
# checkout lives in a synchronized folder.
ditto --norsrc --noextattr "$PRODUCT" "$STAGE/Openzip.app"
APP="$STAGE/Openzip.app"
chmod +x "$APP/Contents/Resources/7zz"
xattr -cr "$APP"

# Sign nested code first, then the Finder and Quick Look extensions, then the app.
codesign --force --sign - "$APP/Contents/Resources/7zz"
codesign --force --sign - \
    --entitlements "$ROOT/Extensions/FinderSync/FinderSync.entitlements" \
    "$APP/Contents/PlugIns/OpenzipFinder.appex"
codesign --force --sign - \
    --entitlements "$ROOT/Extensions/QuickLook/QuickLook.entitlements" \
    "$APP/Contents/PlugIns/OpenzipQuickLook.appex"
codesign --force --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

pkill -x Openzip 2>/dev/null || true
pkill -x ArchiveDesk 2>/dev/null || true
pkill -x ArchiveDeskFinder 2>/dev/null || true
pkill -x ArchiveDeskQuickLook 2>/dev/null || true
pkill -x OpenzipFinder 2>/dev/null || true
pkill -x OpenzipQuickLook 2>/dev/null || true

OLD_DEST="/Applications/归档台.app"
if [[ -d "$OLD_DEST" ]]; then
    pluginkit -r "$OLD_DEST/Contents/PlugIns/ArchiveDeskFinder.appex" 2>/dev/null || true
    pluginkit -r "$OLD_DEST/Contents/PlugIns/ArchiveDeskQuickLook.appex" 2>/dev/null || true
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister" -u "$OLD_DEST" >/dev/null 2>&1 || true
fi

DEST="/Applications/Openzip.app"
rm -rf "$DEST" "$OLD_DEST"
ditto "$APP" "$DEST"
# Refresh the bundle's metadata after replacing it at the same install path.
touch "$DEST" "$DEST/Contents/Info.plist" "$DEST/Contents/Resources/OpenzipIcon.icns"

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/OpenzipFinder.appex"
pluginkit -a "$DEST/Contents/PlugIns/OpenzipQuickLook.appex"
pluginkit -e use -i local.david.openzip.finder
pluginkit -e use -i local.david.openzip.quicklook

# Dock keeps in-memory icon representations across in-place upgrades. Restart
# only Dock so its application and minimized-window tiles pick up the new
# bundle icon; Dock rebuilds its own cache and all preferences stay intact.
killall Dock 2>/dev/null || true
qlmanage -r cache >/dev/null 2>&1 || true
qlmanage -r >/dev/null 2>&1 || true
killall Finder 2>/dev/null || true
sleep 3

echo "已安装：$DEST"
pluginkit -m -i local.david.openzip.finder
pluginkit -m -i local.david.openzip.quicklook
