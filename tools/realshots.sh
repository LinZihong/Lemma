#!/bin/zsh
# Waits until the screen is unlocked, then runs the self-test in a visible window and
# screenshots the real window at every snapshot step into $1 (default scratch t2).
cd "$(dirname "$0")/.."
OUT=${1:-/private/tmp/claude-502/s/573804578806/scratchpad/t2}
locked() { swift -e 'import CoreGraphics; let d = CGSessionCopyCurrentDictionary() as? [String: Any]; print((d?["CGSSessionScreenIsLocked"] as? Int) ?? 0)' 2>/dev/null; }
for i in {1..110}; do [[ "$(locked)" == "0" ]] && break; sleep 30; done
[[ "$(locked)" == "0" ]] || { echo "still locked; gave up"; exit 1; }
sleep 3
rm -rf "$OUT"; mkdir -p "$OUT"; cp Samples/sample-paper.pdf "$OUT/paper.pdf"
pkill -f "build.noindex/Lemma.app/Contents/MacOS/Lemma"; sleep 0.5
defaults delete app.lemma.reader positions 2>/dev/null
LEMMA_SELFTEST="$OUT" LEMMA_SELFTEST_REAL=1 LEMMA_SELFTEST_FILE="$OUT/paper.pdf" LEMMA_SELFTEST_QUIT=1 \
  build.noindex/Lemma.app/Contents/MacOS/Lemma -ApplePersistenceIgnoreState YES 2>&1 | while IFS= read -r line; do
    echo "$line"
    if [[ "$line" == burst\ * ]]; then
      for k in 01 02 03 04 05 06 07 08 09 10 11 12; do tools/shot.sh Lemma "$OUT/burst-$k.png" >/dev/null 2>&1; done
    fi
    if [[ "$line" == snap\ * ]]; then
      name=${line#snap }
      sleep ${SHOT_DELAY:-0.25}
      tools/shot.sh Lemma "$OUT/real-$name.png" >/dev/null 2>&1 || echo "capture failed for $name"
    fi
  done
ls "$OUT"/real-*.png
