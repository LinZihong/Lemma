#!/bin/zsh
# tools/regress.sh [-q] [-o outdir] <base> [<head>]
#
# Does <head> (a commit, branch or tag; default HEAD) behave like <base> on this Mac?
# Builds both in worktrees of their own, runs the same checks on each, and prints PASS or FAIL
# with every difference. Both are built with this Mac's Xcode and run on this Mac's macOS, so a
# difference comes from the code, never from the toolchain. Run it on macOS 26 and on 27.
#
#   -q  quick: one base run instead of two. Two runs tell noise (a caret's blink, a window that
#       happened to be key) from change: a pixel or line counts as changed only if <head>
#       differs from both runs of <base>.
#   -o  where to keep the results (default $TMPDIR/lemma-regress/<time>).
#
# What it compares (see docs/BEHAVIOR.md for what each protects):
#   - the binary: architectures, and the minimum macOS and SDK it records;
#   - opening a file without editing: the file stays byte for byte the same (absolute check);
#   - tools/selftest's report, its saved files (as tools/regress/pdfdump reads them) and its
#     snapshots (tools/regress/imgdiff);
#   - tools/popups on the sample paper and on the file the self-test saved.
#
# It never touches an installed Lemma: each build is a copy with its own bundle identifier
# (app.lemma.reader.regress), so its settings and saved places are its own, and it is run
# directly, so no running Lemma is quit. Builds are cached by commit in $TMPDIR/lemma-regress/cache.
# The self-test opens windows on screen for about 80 seconds a run; leave the Mac alone meanwhile.

emulate -L zsh
setopt pipe_fail
ROOT=${0:A:h:h}
QUICK=0; OUT=
while getopts "qo:" opt; do case $opt in q) QUICK=1;; o) OUT=$OPTARG;; *) exit 2;; esac; done
shift $((OPTIND - 1))
(( $# >= 1 )) || { sed -n '2,4p' $0 | sed 's/^# //'; exit 2 }
BASE_REV=$1; HEAD_REV=${2:-HEAD}
BASE=$(git -C $ROOT rev-parse --verify "$BASE_REV^{commit}") || exit 2
HEAD_SHA=$(git -C $ROOT rev-parse --verify "$HEAD_REV^{commit}") || exit 2
TOP=${TMPDIR:-/tmp}/lemma-regress
OUT=${OUT:-$TOP/$(date +%Y%m%d-%H%M%S)}
CACHE=$TOP/cache
mkdir -p $OUT $CACHE
BUNDLE=app.lemma.reader.regress
print "base $BASE_REV (${BASE:0:9})  head $HEAD_REV (${HEAD_SHA:0:9})  results in $OUT"
print "built with Xcode $(xcodebuild -version 2>/dev/null | head -1 | cut -d' ' -f2), SDK $(xcrun --show-sdk-version), on macOS $(sw_vers -productVersion)"

FAILS=()
fail() { FAILS+=("$1"); print "  CHANGED  $1" }
same() { print "  same     $1" }

# ---- Tools -----------------------------------------------------------------------------------
mkdir -p $OUT/bin
for t in imgdiff pdfdump; do
  swiftc -O $ROOT/tools/regress/$t.swift -o $OUT/bin/$t 2>$OUT/bin/$t.log || { print "cannot build $t:"; cat $OUT/bin/$t.log; exit 2 }
done

# ---- Build -----------------------------------------------------------------------------------
WORKTREES=()
cleanup() { for w in $WORKTREES; do git -C $ROOT worktree remove --force $w 2>/dev/null; done }
trap cleanup EXIT INT TERM

# prepare <tag> <sha>: a worktree at $OUT/<tag>/src and the app at $OUT/<tag>/Lemma.app.
prepare() {
  local tag=$1 sha=$2 dir=$OUT/$1
  mkdir -p $dir
  git -C $ROOT worktree add --detach --quiet $dir/src $sha || return 1
  WORKTREES+=($dir/src)
  if [[ ! -d $CACHE/$sha/Lemma.app ]]; then
    print "building $tag (${sha:0:9})…"
    ( cd $dir/src && ./build.sh >$dir/build.log 2>&1 ) || { print "build of $tag failed:"; tail -20 $dir/build.log; return 1 }
    rm -rf $CACHE/$sha.tmp; mkdir -p $CACHE/$sha.tmp
    ditto $dir/src/build.noindex/Lemma.app $CACHE/$sha.tmp/Lemma.app
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE" $CACHE/$sha.tmp/Lemma.app/Contents/Info.plist
    codesign --force --deep --sign - $CACHE/$sha.tmp/Lemma.app >/dev/null 2>&1
    rm -rf $CACHE/$sha; mv $CACHE/$sha.tmp $CACHE/$sha
  else
    print "$tag (${sha:0:9}) from the cache"
  fi
  ditto $CACHE/$sha/Lemma.app $dir/Lemma.app
}
prepare base $BASE || exit 2
prepare head $HEAD_SHA || exit 2

# run <tag> <dir> [VAR=value…]: one run of a build with a fresh set of settings, at most 150 s.
run() {
  local tag=$1 dir=$2; shift 2
  defaults delete $BUNDLE >/dev/null 2>&1
  env "$@" perl -e 'alarm shift; exec @ARGV' 150 \
    $OUT/$tag/Lemma.app/Contents/MacOS/Lemma -ApplePersistenceIgnoreState YES >$dir/stdout.txt 2>&1
  local s=$?
  defaults delete $BUNDLE >/dev/null 2>&1
  return $s
}

# ---- 1. The binary ---------------------------------------------------------------------------
print "\n1. The binary"
binfo() {
  local b=$OUT/$1/Lemma.app/Contents/MacOS/Lemma
  print "archs $(lipo -archs $b)"
  otool -l $b | grep -A4 LC_BUILD_VERSION | awk '/minos|sdk/ {print $1, $2}'
}
binfo base >$OUT/base/binary.txt; binfo head >$OUT/head/binary.txt
if diff -q $OUT/base/binary.txt $OUT/head/binary.txt >/dev/null; then same "architectures, minimum macOS and SDK: $(tr '\n' ' ' <$OUT/head/binary.txt)"
else fail "binary: $(tr '\n' ' ' <$OUT/base/binary.txt)-> $(tr '\n' ' ' <$OUT/head/binary.txt)"; fi

# ---- 2. Opening without editing (absolute: must hold for head whatever base does) ------------
print "\n2. Opening a file without editing it"
d=$OUT/head/openonly; mkdir -p $d; cp $ROOT/Samples/sample-paper.pdf $d/paper.pdf
run head $d LEMMA_SELFTEST=$d LEMMA_SELFTEST_FILE=$d/paper.pdf LEMMA_SELFTEST_OPENONLY=1
if cmp -s $ROOT/Samples/sample-paper.pdf $d/paper.pdf && grep -q "open only: edited \[false\]" $d/stdout.txt; then
  same "the file is byte for byte unchanged and not marked edited (F1)"
else fail "opening the sample paper changed it or marked it edited (F1): see $d/stdout.txt"; fi

# ---- 3. The self-test ------------------------------------------------------------------------
print "\n3. The self-test (about 80 s a run)"
selftest() {
  local tag=$1 d=$2
  rm -rf $d; mkdir -p $d; cp $ROOT/Samples/sample-paper.pdf $d/paper.pdf
  print -n "  $tag: "
  run $tag $d LEMMA_SELFTEST=$d LEMMA_SELFTEST_FILE=$d/paper.pdf LEMMA_SELFTEST_QUIT=1
  if grep -q "^selftest done" $d/stdout.txt; then print "done"; else print "did not finish"; fi
  # The report without what changes from run to run: times, addresses, timing samples.
  grep -vE '^[0-9]{4}-[0-9]{2}-[0-9]{2} |samples \(ms|CoreGraphics PDF has logged|^file written:' $d/stdout.txt \
    | sed -E 's/0x[0-9a-f]+/0x…/g' >$d/report.txt
  grep '^file written:' $d/stdout.txt | sort -u >$d/writes.txt
  for f in saved reading-copy paper; do
    if [[ -f $d/$f.pdf ]]; then $OUT/bin/pdfdump $d/$f.pdf >$d/$f.dump 2>/dev/null; else print "missing" >$d/$f.dump; fi
  done
}
selftest base $OUT/base/run1
(( QUICK )) || selftest base $OUT/base/run2
selftest head $OUT/head/run1
B1=$OUT/base/run1 B2=$OUT/base/run2 H=$OUT/head/run1
(( QUICK )) && B2=$B1

grep -q "^selftest done" $H/stdout.txt || fail "the self-test of head did not finish: see $H/stdout.txt"

# compare3 <label> <file>: same if head's file equals either base run's.
compare3() {
  if cmp -s $H/$2 $B1/$2 || cmp -s $H/$2 $B2/$2; then same "$1"
  else fail "$1"; diff $B1/$2 $H/$2 | sed 's/^/             /' | cut -c1-200 | head -30; fi
}
compare3 "self-test report" report.txt
compare3 "how files were written (patched / fallback)" writes.txt
compare3 "saved.pdf, saved as a copy mid-session (F2–F6)" saved.dump
compare3 "paper.pdf, saved in place at the end (F2–F6)" paper.dump
compare3 "reading-copy.pdf (F11)" reading-copy.dump

mkdir -p $OUT/snapshot-diffs
snaps_changed=0; thin=()
for f in $B1/*.png(N) $H/*.png(N); do print ${f:t}; done | sort -u | while read n; do
  if [[ ! -f $H/$n ]]; then fail "snapshot $n: missing in head"; snaps_changed=1; continue; fi
  if [[ ! -f $B1/$n ]]; then fail "snapshot $n: new in head"; snaps_changed=1; continue; fi
  if (( QUICK )); then r=$($OUT/bin/imgdiff $H/$n $B1/$n -o $OUT/snapshot-diffs/$n)
  else r=$($OUT/bin/imgdiff $H/$n $B1/$n $B2/$n -o $OUT/snapshot-diffs/$n); fi
  if [[ $r == same ]]; then rm -f $OUT/snapshot-diffs/$n
  elif [[ $r == "thin lines only"* ]]; then thin+=("$n")   # see tools/regress/imgdiff.swift
  else fail "snapshot $n: $r"; snaps_changed=1; fi
done
(( snaps_changed )) || same "all snapshots"
(( ${#thin} )) && print "  note     lines 1–2 px thick differ in ${thin[*]} (not counted; drawn in snapshot-diffs)"

# ---- 4. tools/popups -------------------------------------------------------------------------
print "\n4. tools/popups"
mkdir -p $OUT/popups-in
cp $ROOT/Samples/sample-paper.pdf $OUT/popups-in/
[[ -f $B1/saved.pdf ]] && cp $B1/saved.pdf $OUT/popups-in/selftest-saved.pdf
for tag in base head; do
  zsh $OUT/$tag/src/tools/popups/run.sh $OUT/popups-in $OUT/$tag/popups >$OUT/$tag/popups.txt 2>&1
  sed -E 's/detach [0-9.]+s save [0-9.]+s //g' $OUT/$tag/popups.txt >$OUT/$tag/popups.norm
done
if grep -q FAIL $OUT/head/popups.norm; then fail "tools/popups reports FAIL for head:"; grep FAIL $OUT/head/popups.norm | sed 's/^/             /'
elif cmp -s $OUT/base/popups.norm $OUT/head/popups.norm; then same "tools/popups: every file OK, as for base"
else fail "tools/popups: output differs from base"; diff $OUT/base/popups.norm $OUT/head/popups.norm | sed 's/^/             /' | head -20; fi

# ---- Verdict ---------------------------------------------------------------------------------
print
if (( ${#FAILS} == 0 )); then
  print "PASS: head behaves like base in everything checked."
  exit 0
fi
print "FAIL: ${#FAILS} difference(s). A difference is not always a bug: one the change means to"
print "make is fine if docs/BEHAVIOR.md says so. Snapshot differences are drawn in red in"
print "  $OUT/snapshot-diffs"
exit 1
