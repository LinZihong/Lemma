#!/bin/zsh
# selftest.sh <outdir> : runs the scripted UI session on a fresh copy of the sample paper.
cd "$(dirname "$0")/.."
OUT=${1:-/private/tmp/claude-502/s/573804578806/scratchpad/t1}
rm -rf "$OUT"; mkdir -p "$OUT"; cp Samples/sample-paper.pdf "$OUT/paper.pdf"
pkill -x Lemma; sleep 0.3
LEMMA_SELFTEST="$OUT" LEMMA_SELFTEST_FILE="$OUT/paper.pdf" LEMMA_SELFTEST_QUIT=1 \
  timeout 90 build.noindex/Lemma.app/Contents/MacOS/Lemma -ApplePersistenceIgnoreState YES 2>&1 | grep -v "^\s*$"
