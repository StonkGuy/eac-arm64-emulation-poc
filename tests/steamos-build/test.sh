#!/bin/sh
# Check SteamOS build orchestration without cloning or compiling FEX.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=$HERE/../../scripts/steamos/build-fex.sh
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT HUP INT TERM
mkdir -p "$d/bin"
cat > "$d/bin/git" <<'EOF'
#!/bin/sh
{ printf 'git'; printf ' <%s>' "$@"; printf '\n'; } >> "$MOCK_LOG"
case "$1" in
clone) for target do :; done; mkdir -p "$target/.git"; : > "$MOCK_TAG_FILE";;
fetch)
  case "$*" in
    *refs/tags/eac-2611.3:refs/tags/eac-2611.3*) : > "$MOCK_TAG_FILE";;
  esac;;
cat-file) [ -f "$MOCK_TAG_FILE" ];;
diff) [ "${MOCK_DIRTY:-0}" = 0 ];;
rev-parse)
  if [ "$2" = HEAD ]; then
    echo "${MOCK_HEAD:-0a3f5ed6616b170168d6c12a3bb213082c1a67c1}"
  elif [ "$2" = --short ]; then
    echo oldhead
  elif [ -f "$MOCK_TAG_FILE" ]; then
    echo 0a3f5ed6616b170168d6c12a3bb213082c1a67c1
  else
    exit 128
  fi;;
esac
EOF
cat > "$d/bin/cmake" <<'EOF'
#!/bin/sh
{ printf 'cmake'; printf ' <%s>' "$@"; printf '\n'; } >> "$MOCK_LOG"
if [ "$1" = --install ]; then
  mkdir -p "$DESTDIR"
  echo staged > "$DESTDIR/marker"
fi
EOF
printf '#!/bin/sh\necho 3\n' > "$d/bin/nproc"
chmod +x "$d/bin/"*
unset JOBS MOCK_HEAD MOCK_DIRTY
export PATH="$d/bin:$PATH" WORK="$d/work with spaces" MOCK_LOG="$d/commands" MOCK_TAG_FILE="$d/has-tag"
sh "$SCRIPT" > "$d/out" 2>&1 || { cat "$d/out"; exit 1; }
grep -q '^git <clone> <--depth> <1> <--branch> <eac-2611.3>' "$MOCK_LOG"
if grep -q '<--recurse-submodules>' "$MOCK_LOG"; then echo 'FAIL clone used --recurse-submodules' >&2; exit 1; fi
echo 'ok   clone fetches only the pinned tag without unused submodules'
grep -q '^git <submodule> <update> <--init> <--recursive> <--depth> <1> <--> <Source/Common/cpp-optparse> <External/fmt> <External/drm-headers> <External/xxhash> <External/jemalloc_glibc> <External/range-v3> <External/unordered_dense> <External/rpmalloc>$' "$MOCK_LOG"
echo 'ok   shallow-fetches only the eight Runtime dependencies'
grep -q '^cmake <--build> <build-steam> <--target> <FEX> <FEXBash> <FEXGetConfig> <FEXOfflineCompiler> <FEXServer> <FEXServerManager> <FEXpidof> <FEXCompatTool> <-j3>$' "$MOCK_LOG"
echo 'ok   builds only the eight runtime tools with the detected job count'
grep -q '^cmake <--install> <build-steam> <--component> <Runtime> <--strip>$' "$MOCK_LOG"
[ -s "$WORK/stage/marker" ]
echo 'ok   strips only the staged Runtime component'
: > "$MOCK_LOG"
JOBS=2 sh "$SCRIPT" > "$d/out" 2>&1 || { cat "$d/out"; exit 1; }
if grep -q '^git <clone>' "$MOCK_LOG"; then echo 'FAIL existing checkout was cloned again' >&2; exit 1; fi
if grep -q '^git <fetch>' "$MOCK_LOG"; then echo 'FAIL existing checkout fetched again' >&2; exit 1; fi
grep -q '^git <submodule> <update>' "$MOCK_LOG"
grep -q '<-j2>$' "$MOCK_LOG"
echo 'ok   reuses an existing checkout and respects JOBS'
: > "$MOCK_LOG"
rm -f "$MOCK_TAG_FILE"
MOCK_HEAD=old-clean-checkout sh "$SCRIPT" > "$d/out" 2>&1 || { cat "$d/out"; exit 1; }
grep -q '^git <fetch> <--depth> <1> <origin> <refs/tags/eac-2611.3:refs/tags/eac-2611.3>$' "$MOCK_LOG"
grep -q '^git <checkout> <-q> <eac-2611.3>$' "$MOCK_LOG"
grep -q '^git <submodule> <update>.*<Source/Common/cpp-optparse>.*<External/rpmalloc>$' "$MOCK_LOG"
echo 'ok   clean checkout migration fetches the pinned tag and uses selected dependencies'
: > "$MOCK_LOG"
rm -f "$MOCK_TAG_FILE"
if MOCK_HEAD=old-dirty-checkout MOCK_DIRTY=1 sh "$SCRIPT" > "$d/out" 2>&1; then
  echo 'FAIL dirty checkout was upgraded' >&2; exit 1
fi
if grep -q '^git <fetch>' "$MOCK_LOG"; then echo 'FAIL dirty checkout ran git fetch' >&2; exit 1; fi
if grep -q '^git <checkout>' "$MOCK_LOG"; then echo 'FAIL dirty checkout ran git checkout' >&2; exit 1; fi
echo 'ok   dirty checkout is refused without fetching or switching tags'
echo PASS
