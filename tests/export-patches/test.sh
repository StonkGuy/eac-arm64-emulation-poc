#!/bin/sh
# Verify scripts/export-patches.sh derives patch count dynamically past 53, deepens shallow fetches, and filters non-source/skipped commits.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=$HERE/../../scripts/export-patches.sh
unset FEX_REPO FEX_EAC_TAG FEX_EAC_SHA BASE OUT DEPTH SKIP
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT HUP INT TERM

git init -q --bare "$d/origin.git"
{
  printf 'commit refs/heads/main\nmark :1\ncommitter T <t@t> 1700000000 +0000\ndata 4\nbase\nM 100644 inline Source/foo.cpp\ndata 2\n0\n\n'
  mark=2
  i=1
  while [ $i -le 40 ]; do
    printf 'commit refs/heads/main\nmark :%d\ncommitter T <t@t> %d +0000\ndata 7\nsrc-%03d\nfrom :%d\nM 100644 inline Source/foo.cpp\ndata 4\n%03d\n\n' "$mark" $((1700000000 + mark)) "$i" $((mark - 1)) "$i"
    mark=$((mark + 1))
    i=$((i + 1))
  done
  printf 'commit refs/heads/main\nmark :%d\ncommitter T <t@t> %d +0000\ndata 9\ntest-only\nfrom :%d\nM 100644 inline eac-tests/sample/test.c\ndata 6\nint x;\n\n' "$mark" $((1700000000 + mark)) $((mark - 1))
  mark=$((mark + 1))
  printf 'commit refs/heads/main\nmark :%d\ncommitter T <t@t> %d +0000\ndata 11\nskip-commit\nfrom :%d\nM 100644 inline Source/skip.cpp\ndata 2\ns\n\n' "$mark" $((1700000000 + mark)) $((mark - 1))
  skip_mark=$mark
  mark=$((mark + 1))
  while [ $i -le 86 ]; do
    printf 'commit refs/heads/main\nmark :%d\ncommitter T <t@t> %d +0000\ndata 7\nsrc-%03d\nfrom :%d\nM 100644 inline Source/foo.cpp\ndata 4\n%03d\n\n' "$mark" $((1700000000 + mark)) "$i" $((mark - 1)) "$i"
    mark=$((mark + 1))
    i=$((i + 1))
  done
  printf 'tag eac-test\nfrom :%d\ntagger T <t@t> 1700000200 +0000\ndata 8\neac-test\n' $((mark - 1))
} | git -C "$d/origin.git" fast-import --quiet

BASE=$(git -C "$d/origin.git" rev-parse main~88)
TIP=$(git -C "$d/origin.git" rev-parse "eac-test^{commit}")
SKIP_SHA=$(git -C "$d/origin.git" log --format=%H --grep='^skip-commit$' main | head -n 1 | cut -c1-10)

FEX_REPO="file://$d/origin.git" FEX_EAC_TAG=eac-test FEX_EAC_SHA="$TIP" BASE="$BASE" OUT="$d/patches" DEPTH=25 SKIP="$SKIP_SHA"   sh "$SCRIPT" > "$d/out" 2>&1 || { cat "$d/out"; exit 1; }

count=$(ls -1 "$d/patches/"[0-9]*.patch | wc -l | tr -d ' ')
[ "$count" = 86 ] || { echo "FAIL expected 86 patches, got $count" >&2; exit 1; }
echo 'ok   exported 86 source commits past hardcoded 53 using shallow --deepen'

ls "$d/patches/0001-"*.patch >/dev/null 2>&1 || { echo 'FAIL missing 0001 patch' >&2; exit 1; }
if ls "$d/patches/0021-"*.patch >/dev/null 2>&1; then echo 'FAIL unexpected 0021 patch' >&2; exit 1; fi
ls "$d/patches/0073-"*.patch >/dev/null 2>&1 || { echo 'FAIL missing 0073 patch' >&2; exit 1; }
ls "$d/patches/0074-"*.patch >/dev/null 2>&1 || { echo 'FAIL missing dynamic 0074 patch' >&2; exit 1; }
ls "$d/patches/0106-"*.patch >/dev/null 2>&1 || { echo 'FAIL missing dynamic 0106 patch' >&2; exit 1; }
if ls "$d/patches/0107-"*.patch >/dev/null 2>&1; then echo 'FAIL unexpected 0107 patch' >&2; exit 1; fi
echo 'ok   preserved historical numbering and incremented dynamically past 0073'

if grep -rl 'test-only\|skip-commit' "$d/patches" >/dev/null 2>&1; then
  echo 'FAIL exported non-source or skipped commit' >&2; exit 1
fi
echo 'ok   excluded eac-tests-only and skipped commits'
echo PASS
