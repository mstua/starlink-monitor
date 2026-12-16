#!/bin/bash
# Збирає Сканер.app і DMG (на macOS). Використання: ./build.sh [x86_64|arm64|universal]
set -euo pipefail
trap 'echo "::error::Збій у рядку $LINENO: $BASH_COMMAND"' ERR
ARCH="${1:-universal}"
APP="build/Сканер.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
build_one(){
  # помилки компілятора показуються в GitHub як анотації
  xcrun -sdk macosx swiftc -O -parse-as-library -target "$1-apple-macos11.0" Sources/*.swift -o "build/Skaner-$1" 2>&1 \
    | tee "build/swiftc-$1.log" \
    | sed -E 's#^(/[^:]+):([0-9]+):([0-9]+): error: (.*)$#::error file=\1,line=\2,col=\3::\4#'
  if [ ! -f "build/Skaner-$1" ]; then
    grep -E "error|Error" "build/swiftc-$1.log" | head -20 | while IFS= read -r l; do echo "::error::$l"; done
    return 1
  fi
}
if [ "$ARCH" = universal ]; then
  build_one x86_64; build_one arm64
  lipo -create build/Skaner-x86_64 build/Skaner-arm64 -output "$APP/Contents/MacOS/Skaner"
else
  build_one "$ARCH"; cp "build/Skaner-$ARCH" "$APP/Contents/MacOS/Skaner"
fi
cp Info.plist "$APP/Contents/"
# іконка
mkdir -p build/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) assets/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"
perl -e 'alarm 60; exec @ARGV' "$APP/Contents/MacOS/Skaner" --selftest > build/selftest.log 2>&1 || st=$?
while IFS= read -r l; do echo "::notice::selftest: $l"; done < build/selftest.log
[ "${st:-0}" = 0 ]
mkdir -p build/dmg && cp -R "$APP" build/dmg/ && ln -s /Applications build/dmg/Applications
ok=0
for n in 1 2 3 4 5; do
  if hdiutil create -volname "Skaner" -srcfolder build/dmg -ov -format UDZO "Skaner-macOS.dmg"; then ok=1; break; fi
  echo "hdiutil спроба $n не вдалася, повтор"; sleep 10
done
[ $ok = 1 ]
ls -lh Skaner-macOS.dmg
