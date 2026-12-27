#!/bin/bash
# Builds the app and its DMG into build/. "./build.sh app" stops before the DMG.
set -euo pipefail
cd "$(dirname "$0")"
NAME="Usage Bar"; ID="app.grabbit.usagebar"; VERSION="1.0"
OUT=build; APP="$OUT/$NAME.app"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for arch in arm64 x86_64; do swiftc -O -swift-version 5 -target $arch-apple-macosx14.0 App/*.swift -o "$OUT/app-$arch"; done
lipo -create "$OUT"/app-* -output "$APP/Contents/MacOS/$NAME"; rm "$OUT"/app-*
cp tools/icon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>$NAME</string><key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$ID</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string><key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSUIElement</key><true/></dict></plist>
P
plutil -lint -s "$APP/Contents/Info.plist"
# "-" signs without an identity. With a paid Developer ID, set SIGN to it and notarize the DMG.
codesign --force --options runtime --sign "${SIGN:--}" "$APP"
codesign --verify --strict "$APP"
"$APP/Contents/MacOS/$NAME" --self-test
[ "${1:-}" = app ] && exit

mkdir "$OUT/dmg"; cp -Rc "$APP" "$OUT/dmg/"; ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -quiet -ov -volname "$NAME" -srcfolder "$OUT/dmg" -format UDZO "$OUT/Usage-Bar.dmg"
rm -rf "$OUT/dmg"; ls -lh "$OUT/Usage-Bar.dmg"
