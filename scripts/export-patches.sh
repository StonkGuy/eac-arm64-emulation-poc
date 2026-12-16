#!/bin/sh
# Regenerates patches/ from the patched FEX: one file per commit of StonkGuy/FEX between the upstream base (BASE) and the pinned tag,
# leaving out merge commits and the commits that only add eac-tests/, EAC-README.md or CI (.github/), and the eac-tests/ part of a commit that also
# changes source (each patch holds only the FEX source change; the tests live in the tag's eac-tests/). patches/withdrawn/ and patches/README.md stay.
#   scripts/export-patches.sh
# The tag and commit are the ones scripts/build-fex.sh pins; NUMBERS keeps the 53 historical eac-2611.1 patch numbers
# docs/patches.md uses in commit order (since eac-2610.2 patches arrived through merged pull requests, commit order is
# not number order). Any later commits on the branch are numbered sequentially after them.
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
pin() { sed -n "s/^$1=//p" "$REPO/scripts/build-fex.sh" | head -n 1; }
FEX_REPO=${FEX_REPO:-$(pin FEX_REPO)}
FEX_EAC_TAG=${FEX_EAC_TAG:-$(pin FEX_EAC_TAG)}
FEX_EAC_SHA=${FEX_EAC_SHA:-$(pin FEX_EAC_SHA)}
BASE=${BASE:-4f9c1f1e36443d22d7655477e34f51b95b685bf1}   # FEX-2611.1
OUT=${OUT:-$REPO/patches}
DEPTH=${DEPTH:-500}
# A patch and its revert on the branch (net zero): left out
SKIP=${SKIP-"653137cd04 025dab6680"}
NUMBERS="0001 0002 0003 0004 0005 0006 0007 0008 0009 0010 0011 0012 0013 0014 0015 0016 0017 0018 0019 0020
0022 0023 0024 0025 0026 0033 0035 0036 0037 0039 0046 0042 0041 0043 0044 0045 0047 0038 0051 0048
0049 0050 0052 0053 0054 0055 0056 0060 0065 0070 0071 0072 0073"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT HUP INT TERM
git init -q "$T"
git -C "$T" fetch -q --depth "$DEPTH" "$FEX_REPO" "refs/tags/$FEX_EAC_TAG:refs/tags/$FEX_EAC_TAG"
rounds=0
while ! git -C "$T" cat-file -e "$BASE^{commit}" 2>/dev/null; do
  [ -s "$T/.git/shallow" ] && [ "$rounds" -lt 10 ] ||
    { echo "$BASE not reachable from $FEX_EAC_TAG" >&2; exit 1; }
  rounds=$((rounds + 1))
  git -C "$T" fetch -q --deepen "$DEPTH" "$FEX_REPO" "refs/tags/$FEX_EAC_TAG"
done
[ "$(git -C "$T" rev-parse "$FEX_EAC_TAG^{commit}")" = "$FEX_EAC_SHA" ] ||
  { echo "$FEX_EAC_TAG is not $FEX_EAC_SHA" >&2; exit 1; }

COMMITS=$(git -C "$T" rev-list --reverse --no-merges "$BASE..$FEX_EAC_SHA" -- . ':!eac-tests' ':!EAC-README.md' ':!.github')
for c in $SKIP; do
  COMMITS=$(printf '%s\n' "$COMMITS" | grep -v "^$c" || true)
done
[ -n "$COMMITS" ] || { echo "no source commits between $BASE and $FEX_EAC_SHA" >&2; exit 1; }

max=0
for n in $NUMBERS; do
  v=$(printf '%s\n' "$n" | sed 's/^0*//')
  [ "$v" -gt "$max" ] && max=$v
done
next=$((max + 1))

set -- $NUMBERS
mkdir -p "$OUT"
rm -f "$OUT"/[0-9]*.patch
for c in $COMMITS; do
  if [ $# -gt 0 ]; then
    num=$(printf '%s\n' "$1" | sed 's/^0*//')
    shift
  else
    num=$next
    next=$((next + 1))
  fi
  f=$(git -C "$T" -c core.abbrev=7 format-patch --no-signature -q -1 "$c" --start-number "$num" -o "$OUT" -- . ':!eac-tests' ':!EAC-README.md' ':!.github')
  echo "$(basename "$f")"
done
