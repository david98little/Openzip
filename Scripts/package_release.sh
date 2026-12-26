#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-$(awk '/MARKETING_VERSION:/ {gsub(/"/, "", $2); print $2; exit}' "$ROOT/project.yml")}"
APP="${2:-/Applications/Openzip.app}"
OUT="$ROOT/outputs"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/OpenzipPackage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

if [[ ! -d "$APP" ]]; then
    echo "找不到已安装的 Openzip：$APP" >&2
    exit 1
fi

BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
if [[ "$BUILT_VERSION" != "$VERSION" ]]; then
    echo "版本不一致：应用是 $BUILT_VERSION，打包目标是 $VERSION" >&2
    exit 1
fi

codesign --verify --deep --strict "$APP"
mkdir -p "$OUT"

# 可直接拖进「应用程序」的 DMG
DMG_STAGE="$STAGE/dmg"
mkdir -p "$DMG_STAGE"
ditto "$APP" "$DMG_STAGE/Openzip.app"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create \
    -volname "Openzip $VERSION" \
    -srcfolder "$DMG_STAGE" \
    -ov -format UDZO \
    "$OUT/Openzip-$VERSION.dmg" >/dev/null

# 应用压缩包
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/Openzip-$VERSION.zip"

# 干净源码包（不带本机构建产物、测试样例、输出目录、资源分支与 Git 元数据）。
# 使用显式白名单：新增需要公开的根目录文档或 .github 模板时，必须同步加入这里。
SOURCE_STAGE="$STAGE/source/Openzip"
mkdir -p "$SOURCE_STAGE"
for item in \
    .gitignore .github \
    CHANGELOG.md CODE_OF_CONDUCT.md CONTRIBUTING.md LICENSE PRIVACY.md README.md SECURITY.md THIRD_PARTY_NOTICES.md \
    Package.swift project.yml ArchiveDesk.xcodeproj \
    Assets Config docs Extensions Scripts Sources Tests Vendor; do
    if [[ ! -e "$ROOT/$item" ]]; then
        echo "源码包缺少必需文件或目录：$item" >&2
        exit 1
    fi
    ditto --norsrc --noextattr "$ROOT/$item" "$SOURCE_STAGE/$item"
done
find "$SOURCE_STAGE" \( -name .DS_Store -o -name '._*' -o -name __MACOSX -o -name xcuserdata -o -name '*.xcuserstate' \) -prune -exec rm -rf {} +
ditto -c -k --norsrc --noextattr --keepParent "$SOURCE_STAGE" "$OUT/Openzip-$VERSION-source.zip"
if [[ -n "$(unzip -Z1 "$OUT/Openzip-$VERSION-source.zip" | grep -E '(^__MACOSX/|(^|/)\._)' || true)" ]]; then
    echo "源码包混入了 AppleDouble/__MACOSX 元数据，请检查打包步骤" >&2
    exit 1
fi

cp "$ROOT/Assets/AppIcon-1024.png" "$OUT/Openzip-$VERSION-icon.png"
# 7-Zip 的 LGPL 义务：与可执行包同时提供已核验的对应源码归档。
SEVENZIP_SOURCE="$ROOT/Vendor/7-Zip-26.00-src.tar.xz"
if [[ ! -f "$SEVENZIP_SOURCE" ]]; then
    echo "缺少 7-Zip 26.00 对应源码：$SEVENZIP_SOURCE" >&2
    exit 1
fi
cp "$SEVENZIP_SOURCE" "$OUT/Openzip-$VERSION-7-Zip-26.00-source.tar.xz"
CHECKSUMS="$OUT/Openzip-$VERSION-SHA256SUMS.txt"
(
    cd "$OUT"
    shasum -a 256 \
        "Openzip-$VERSION.dmg" \
        "Openzip-$VERSION.zip" \
        "Openzip-$VERSION-source.zip" \
        "Openzip-$VERSION-icon.png" \
        "Openzip-$VERSION-7-Zip-26.00-source.tar.xz" > "$CHECKSUMS"
)

unzip -tq "$OUT/Openzip-$VERSION.zip" >/dev/null
unzip -tq "$OUT/Openzip-$VERSION-source.zip" >/dev/null
hdiutil verify "$OUT/Openzip-$VERSION.dmg" >/dev/null
(cd "$OUT" && shasum -a 256 -c "Openzip-$VERSION-SHA256SUMS.txt" >/dev/null)

echo "Openzip $VERSION 发布包已完成："
ls -lh "$OUT/Openzip-$VERSION.dmg" "$OUT/Openzip-$VERSION.zip" "$OUT/Openzip-$VERSION-source.zip" "$OUT/Openzip-$VERSION-icon.png" "$OUT/Openzip-$VERSION-7-Zip-26.00-source.tar.xz" "$CHECKSUMS"
