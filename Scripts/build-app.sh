#!/bin/zsh
set -euo pipefail
cd -- "$(dirname "$0")/.."
CINELIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Scripts/Info.plist)"
CINELIST_TARGET="${1:-$PWD/dist/CINELIST-$CINELIST_VERSION.app}"
if [[ "$CINELIST_TARGET" != /* ]]; then CINELIST_TARGET="$PWD/$CINELIST_TARGET"; fi
if [[ "$CINELIST_TARGET" != *.app ]]; then print -u2 "Укажите путь с расширением .app"; exit 1; fi
CINELIST_ZIP="${CINELIST_TARGET%.app}-macOS.zip"
if [[ -f "$CINELIST_TARGET/Contents/MacOS/CineList" ]] && /usr/sbin/lsof -t "$CINELIST_TARGET/Contents/MacOS/CineList" >/dev/null 2>&1; then
    print -u2 "Эта сборка сейчас открыта. Выберите другой путь для новой версии .app."
    exit 1
fi
swift build -c release --product CineList
CINELIST_BIN="$(swift build -c release --show-bin-path)"
CINELIST_STAGE="$(mktemp -d "$PWD/.build/AppStage.XXXXXX")"
CINELIST_APP="$CINELIST_STAGE/CINELIST.app"
mkdir -p "$CINELIST_APP/Contents/MacOS" "$CINELIST_APP/Contents/Resources" "$(dirname "$CINELIST_TARGET")"
cp "$CINELIST_BIN/CineList" "$CINELIST_APP/Contents/MacOS/CineList"
rsync -a --exclude='Seed.sqlite-wal' --exclude='Seed.sqlite-shm' "$CINELIST_BIN/CINELIST_CineList.bundle/" "$CINELIST_APP/Contents/Resources/CINELIST_CineList.bundle/"
rsync -a "$CINELIST_BIN/CINELIST_CineCore.bundle/" "$CINELIST_APP/Contents/Resources/CINELIST_CineCore.bundle/"
cp Scripts/Info.plist "$CINELIST_APP/Contents/Info.plist"
mkdir -p "$CINELIST_STAGE/AppIcon.iconset"
for CINELIST_PIXELS in 16 32 64 128 256 512 1024; do
    sips -z "$CINELIST_PIXELS" "$CINELIST_PIXELS" Sources/CineList/Resources/AppIcon.png --out "$CINELIST_STAGE/AppIcon.iconset/size-$CINELIST_PIXELS.png" >/dev/null
done
cp "$CINELIST_STAGE/AppIcon.iconset/size-16.png" "$CINELIST_STAGE/AppIcon.iconset/icon_16x16.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-32.png" "$CINELIST_STAGE/AppIcon.iconset/icon_16x16@2x.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-32.png" "$CINELIST_STAGE/AppIcon.iconset/icon_32x32.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-64.png" "$CINELIST_STAGE/AppIcon.iconset/icon_32x32@2x.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-128.png" "$CINELIST_STAGE/AppIcon.iconset/icon_128x128.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-256.png" "$CINELIST_STAGE/AppIcon.iconset/icon_128x128@2x.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-256.png" "$CINELIST_STAGE/AppIcon.iconset/icon_256x256.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-512.png" "$CINELIST_STAGE/AppIcon.iconset/icon_256x256@2x.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-512.png" "$CINELIST_STAGE/AppIcon.iconset/icon_512x512.png"
cp "$CINELIST_STAGE/AppIcon.iconset/size-1024.png" "$CINELIST_STAGE/AppIcon.iconset/icon_512x512@2x.png"
iconutil -c icns "$CINELIST_STAGE/AppIcon.iconset" -o "$CINELIST_APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$CINELIST_APP"
if [[ -d "$CINELIST_TARGET" ]]; then
    mv "$CINELIST_TARGET" "$CINELIST_STAGE/Previous.app"
fi
mv "$CINELIST_APP" "$CINELIST_TARGET"
codesign --verify --strict "$CINELIST_TARGET"
ditto -c -k --sequesterRsrc --keepParent "$CINELIST_TARGET" "$CINELIST_ZIP"
print "Готово: $CINELIST_TARGET"
