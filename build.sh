#!/bin/bash
# Збирає Світло.app і DMG (на macOS). Використання: ./build.sh [x86_64|arm64|universal]
set -euo pipefail
ARCH="${1:-universal}"
APP="build/Світло.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
build_one(){ swiftc -O -target "$1-apple-macos11.0" Sources/main.swift -o "build/Svitlo-$1" -framework Cocoa -framework WebKit; }
if [ "$ARCH" = universal ]; then
  build_one x86_64; build_one arm64
  lipo -create build/Svitlo-x86_64 build/Svitlo-arm64 -output "$APP/Contents/MacOS/Svitlo"
else
  build_one "$ARCH"; cp "build/Svitlo-$ARCH" "$APP/Contents/MacOS/Svitlo"
fi
cp Info.plist "$APP/Contents/"
cp Resources/widget.html Resources/extract.js "$APP/Contents/Resources/"
# іконка
mkdir -p build/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) assets/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"
perl -e 'alarm 60; exec @ARGV' "$APP/Contents/MacOS/Svitlo" --selftest
mkdir -p build/dmg && cp -R "$APP" build/dmg/ && ln -s /Applications build/dmg/Applications
ok=0
for n in 1 2 3 4 5; do
  if hdiutil create -volname "Svitlo" -srcfolder build/dmg -ov -format UDZO "Svitlo-macOS.dmg"; then ok=1; break; fi
  echo "hdiutil спроба $n не вдалася, повтор"; sleep 10
done
[ $ok = 1 ]
ls -lh Svitlo-macOS.dmg
