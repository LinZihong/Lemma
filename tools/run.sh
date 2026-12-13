#!/bin/zsh
# Rebuild, relaunch on a PDF, screenshot. run.sh [pdf] [out.png]
cd "$(dirname "$0")/.."
./build.sh | tail -1 || exit 1
osascript -e 'quit app "Lemma"' 2>/dev/null; sleep 0.8; pkill -x Lemma 2>/dev/null
open -a "$PWD/build.noindex/Lemma.app" "${1:-Samples/sample-paper.pdf}"; sleep ${WAIT:-3}
tools/shot.sh Lemma "${2:-/private/tmp/claude-502/s/573804578806/scratchpad/shot.png}"
