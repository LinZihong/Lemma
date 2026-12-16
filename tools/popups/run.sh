#!/bin/zsh
# tools/popups/run.sh <dir-of-pdfs> <out-dir>: saves every PDF (a copy) through NotePopups twice,
# plain and after edits, and checks each result independently (verify.swift, mutool if present).
# Never writes into <dir-of-pdfs>.
set -e
T=${0:A:h}; SRC=$1; OUT=$2
mkdir -p $OUT/bin $OUT/plain $OUT/ops
mkdir -p $OUT/bin/rt && cp $T/roundtrip.swift $OUT/bin/rt/main.swift
swiftc -O $T/../../Sources/Lemma/NotePopups.swift $OUT/bin/rt/main.swift -o $OUT/bin/roundtrip
swiftc -O $T/verify.swift -o $OUT/bin/verify
for f in $SRC/*.pdf; do
  b=${f:t}
  r1=$($OUT/bin/roundtrip "$f" "$OUT/plain/$b" 2>/dev/null | tr '\n' ' ')
  v1=$($OUT/bin/verify "$f" "$OUT/plain/$b" 2>/dev/null)
  r2=$($OUT/bin/roundtrip "$f" "$OUT/ops/$b" fit edit color add delete clear twice 2>/dev/null | tr '\n' ' ')
  v2=$($OUT/bin/verify "$f" "$OUT/ops/$b" edited 2>/dev/null)
  m=$(command -v mutool >/dev/null && mutool info "$OUT/plain/$b" 2>&1 >/dev/null | grep -ci error || true)
  echo "$b | $r1| $v1 | mutool errors ${m:-n/a} | edited: $r2| $v2"
done
