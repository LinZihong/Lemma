#!/bin/sh
# Builds Lemma.app (release, ad-hoc signed) into ./build/Lemma.app
set -e
cd "$(dirname "$0")"
swift build -c release >/tmp/lemma-build.log 2>&1 || { sed "s/\x1b\[[0-9;]*m//g" /tmp/lemma-build.log | grep -E "^/.*error:" | sed "s#.*/Sources/#Sources/#" | sort -u | head -20; echo "BUILD FAILED"; exit 1; }
BIN=$(swift build -c release --show-bin-path)/Lemma
APP=build/Lemma.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"
cp "$BIN" "$APP/Contents/MacOS/Lemma"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/lemma-mathjax.js "$APP/Contents/Resources/"
cp Resources/Fonts/* "$APP/Contents/Resources/Fonts/"
if [ ! -f build/AppIcon.icns ]; then
  mkdir -p build/AppIcon.iconset
  swift tools/make-icon.swift Resources/Fonts build/icon-1024.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
    d=$((s*2)); sips -z $d $d build/icon-1024.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1
# Only the installed copy (~/Applications) should show up as an app; not this build output.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" >/dev/null 2>&1 || true
echo "Built $APP"
