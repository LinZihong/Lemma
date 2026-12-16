#!/bin/zsh
# shot.sh <OwnerName> <out.png>
# winid.swift is compiled once into the temporary folder.
W=${TMPDIR:-/tmp}/lemma-winid
SRC="$(dirname "$0")/winid.swift"
[[ -x "$W" && "$W" -nt "$SRC" ]] || swiftc -O "$SRC" -o "$W" || exit 1
id=$("$W" "$1")
[[ "$id" == 0 ]] && { echo "no window for $1"; exit 1; }
screencapture -x -o -l$id "$2" && echo "$2"
