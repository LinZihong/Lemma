#!/bin/zsh
# tools/sidebar-test.sh [pdf]
#
# Builds this checkout and measures the sidebar's animation, frame by frame, in an invisible window:
# on the PDF (default: the sample paper) and on a 400-page file made from its pages.
# The LEMMA_SIDEBAR_TEST_… switches described in Sources/Lemma/SidebarTest.swift pass through.
# Never touches an installed Lemma: it runs a copy with its own bundle identifier, whose settings it
# deletes afterwards.
emulate -L zsh
ROOT=${0:A:h:h}; PDF=${1:-$ROOT/Samples/sample-paper.pdf}; ID=app.lemma.reader.sidebartest
cd $ROOT && ./build.sh || exit 1
APP=$(mktemp -d)/Lemma.app
ditto build.noindex/Lemma.app $APP
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" $APP/Contents/Info.plist
codesign --force --deep --sign - $APP 2>/dev/null
for pages in "" ${LONG-400}; do
  defaults delete $ID >/dev/null 2>&1
  # Awake, or nothing is animated; scrollers that stay, as with a mouse (BARS=WhenScrolling: as with a trackpad).
  env LEMMA_SIDEBAR_TEST=$PDF ${pages:+LEMMA_SIDEBAR_TEST_PAGES=$pages} caffeinate -u -d -t 600 \
    $APP/Contents/MacOS/Lemma -ApplePersistenceIgnoreState YES -AppleShowScrollBars ${BARS:-Always}
done
defaults delete $ID >/dev/null 2>&1
rm -rf ${APP:h}
