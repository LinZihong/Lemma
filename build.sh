#!/bin/sh
# Builds Lemma.app (release, ad-hoc signed) into ./build.noindex/Lemma.app
# UNIVERSAL=1 ./build.sh builds one app for both Apple silicon and Intel (needs full Xcode).
set -e
cd "$(dirname "$0")"
ARCHS=""
[ "$UNIVERSAL" = 1 ] && ARCHS="--arch arm64 --arch x86_64"
swift build -c release $ARCHS >/tmp/lemma-build.log 2>&1 || { sed "s/\x1b\[[0-9;]*m//g" /tmp/lemma-build.log | grep -E "^/.*error:" | sed "s#.*/Sources/#Sources/#" | sort -u | head -20; echo "BUILD FAILED"; exit 1; }
BIN=$(swift build -c release $ARCHS --show-bin-path)/Lemma
APP=build.noindex/Lemma.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"
cp "$BIN" "$APP/Contents/MacOS/Lemma"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/lemma-mathjax.js "$APP/Contents/Resources/"
cp Resources/Fonts/* "$APP/Contents/Resources/Fonts/"
# The licenses travel with the app.
mkdir -p "$APP/Contents/Resources/Licenses"
cp LICENSE THIRD-PARTY-NOTICES.md LICENSES/Apache-2.0.txt "$APP/Contents/Resources/Licenses/"
# The icon is drawn by tools/make-icon.swift (redrawn when the script changes). 16 and 32 px
# come from its simplified "small" master; larger sizes from the full drawing.
if [ ! -f build.noindex/AppIcon.icns ] || [ tools/make-icon.swift -nt build.noindex/AppIcon.icns ]; then
  rm -rf build.noindex/AppIcon.iconset; mkdir -p build.noindex/AppIcon.iconset
  swift tools/make-icon.swift Resources/Fonts build.noindex/icon-1024.png
  swift tools/make-icon.swift Resources/Fonts build.noindex/icon-small-1024.png small
  px() { if [ "$1" -le 32 ]; then echo build.noindex/icon-small-1024.png; else echo build.noindex/icon-1024.png; fi; }
  for s in 16 32 128 256 512; do
    sips -z $s $s "$(px $s)" --out build.noindex/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
    d=$((s*2)); sips -z $d $d "$(px $d)" --out build.noindex/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build.noindex/AppIcon.iconset -o build.noindex/AppIcon.icns
fi
cp build.noindex/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1
# Only the installed copy (~/Applications) should show up as an app; not this build output.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" >/dev/null 2>&1 || true
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Lemma"))"
