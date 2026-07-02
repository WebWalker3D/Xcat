#!/usr/bin/env bash
# ==============================================================================
#  xcat test suite — hermetic, no real clipboard or display required.
#
#  We put a fake `xclip` on PATH that reads/writes a plain file, so xcat's
#  autodetection picks it up and every copy is observable. Run with:
#
#      tests/run.sh
#
#  Exit status is non-zero if any test fails.
# ==============================================================================

set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
XCAT="$HERE/../xcat"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/xcat.test.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

# --- fake clipboard backend -------------------------------------------------
BIN="$WORK/bin"
mkdir -p "$BIN"
export XCAT_CLIP="$WORK/clipboard"
: > "$XCAT_CLIP"

cat > "$BIN/xclip" <<'STUB'
#!/usr/bin/env bash
# Minimal xclip stand-in. `-o` reads the clipboard; otherwise it writes stdin.
read_mode=0
for a in "$@"; do [ "$a" = "-o" ] && read_mode=1; done
if [ "$read_mode" -eq 1 ]; then cat "$XCAT_CLIP"; else cat > "$XCAT_CLIP"; fi
STUB
chmod +x "$BIN/xclip"

# Only expose our stub backend + coreutils; hide any real clipboard tools so
# autodetection is deterministic across machines.
export PATH="$BIN:/usr/bin:/bin"

clip() { cat "$XCAT_CLIP"; }

# --- tiny test harness ------------------------------------------------------
PASS=0
FAIL=0
note() { printf '  %s\n' "$*"; }
ok()   { PASS=$((PASS+1)); printf 'ok   - %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf 'FAIL - %s\n' "$1"; [ $# -gt 1 ] && note "$2"; }

# assert_eq NAME EXPECTED ACTUAL
assert_eq() {
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2] got [$3]"; fi
}
# assert_rc NAME EXPECTED_RC ACTUAL_RC
assert_rc() {
  if [ "$2" -eq "$3" ]; then ok "$1"; else bad "$1" "expected rc $2 got $3"; fi
}
# assert_contains NAME HAYSTACK NEEDLE
assert_contains() {
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) bad "$1" "[$2] does not contain [$3]" ;;
  esac
}

run() { "$XCAT" "$@"; }   # convenience

# --- fixtures ---------------------------------------------------------------
FILE5="$WORK/five.txt"; printf 'line1\nline2\nline3\nline4\nline5\n' > "$FILE5"
EMPTY="$WORK/empty.txt"; : > "$EMPTY"
NONL="$WORK/nonl.txt"; printf 'x\ny\nz' > "$NONL"
BIN_F="$WORK/bin.dat"; printf 'abc\x00\x01def' > "$BIN_F"
A="$WORK/a.txt"; printf 'AAA\n' > "$A"
B="$WORK/b.txt"; printf 'BBB\n' > "$B"
WS="$WORK/ws.txt"; printf '\n\n\n' > "$WS"
DIR="$WORK/dir"; mkdir -p "$DIR"; printf '1\n2\n' > "$DIR/one.txt"; printf '3\n' > "$DIR/two.txt"

# ============================================================================
#  Tests
# ============================================================================

# whole file
run -q "$FILE5"; assert_eq "copy whole file" "$(cat "$FILE5")" "$(clip)"

# line range
run -q -L 2:4 "$FILE5"; assert_eq "line range 2:4" $'line2\nline3\nline4' "$(clip)"
run -q -L 4: "$FILE5"; assert_eq "line range 4:end" $'line4\nline5' "$(clip)"
run -q -L :2 "$FILE5"; assert_eq "line range :2" $'line1\nline2' "$(clip)"

# stdin
: > "$XCAT_CLIP"; printf 'piped\n' | run -q; assert_eq "stdin copy" "piped" "$(clip)"
: > "$XCAT_CLIP"; printf 'dashed\n' | run -q -; assert_eq "stdin via -" "dashed" "$(clip)"

# empty file is text and copyable (regression: was refused)
: > "$XCAT_CLIP"; run -q "$EMPTY"; rc=$?
assert_rc "empty file accepted" 0 $rc
assert_eq "empty file empty clip" "" "$(clip)"

# whitespace-only file is text
run -q "$WS"; assert_rc "whitespace-only accepted" 0 $?

# line count correct without trailing newline (regression: was off-by-one)
out=$(run "$NONL"); assert_contains "no-trailing-newline count" "$out" "(3 lines)"

# START must be >= 1 (regression: -s 0 crashed sed)
run -q -s 0 "$FILE5" 2>/dev/null; assert_rc "reject START 0" 2 $?
run -q -e 0 "$FILE5" 2>/dev/null; assert_rc "reject END 0" 2 $?
run -q -s abc "$FILE5" 2>/dev/null; assert_rc "reject non-numeric START" 2 $?
run -q -s 5 -e 2 "$FILE5" 2>/dev/null; assert_rc "reject END<START" 2 $?

# binary guard
run -q "$BIN_F" 2>/dev/null; assert_rc "refuse binary file" 1 $?
printf 'ok\x00bad' | run -q 2>/dev/null; assert_rc "refuse binary stdin" 1 $?

# missing / non-regular input
run -q "$WORK/nope" 2>/dev/null; assert_rc "missing file rc" 1 $?

# multiple files: both copied, path-prefixed (regression: extra args dropped)
: > "$XCAT_CLIP"; run -q "$A" "$B"
got=$(clip)
assert_contains "multi includes a path" "$got" "$A"
assert_contains "multi includes b path" "$got" "$B"
assert_contains "multi includes AAA" "$got" "AAA"
assert_contains "multi includes BBB" "$got" "BBB"

# ranges rejected for dir / multi
run -q -L 1:2 "$DIR" 2>/dev/null; assert_rc "reject range+dir" 2 $?
run -q -s 1 "$A" "$B" 2>/dev/null; assert_rc "reject range+multi" 2 $?

# directory mode
: > "$XCAT_CLIP"; run -q "$DIR"
got=$(clip)
assert_contains "dir includes one.txt path" "$got" "$DIR/one.txt"
assert_contains "dir includes two.txt path" "$got" "$DIR/two.txt"

# --types filter
: > "$XCAT_CLIP"; printf 'keep\n' > "$DIR/keep.log"
run -q --types=log "$DIR"
got=$(clip)
assert_contains "types keeps .log" "$got" "keep"
case "$got" in *"line1"*) bad "types excludes .txt" "found txt content" ;; *) ok "types excludes .txt" ;; esac
rm -f "$DIR/keep.log"

# compress round-trips and is reproducible
run -q --compress "$FILE5"; c1=$(clip)
run -q --compress "$FILE5"; c2=$(clip)
assert_eq "compress reproducible" "$c1" "$c2"
assert_eq "compress round-trip" "$(cat "$FILE5")" "$(printf '%s' "$c1" | base64 -d | gunzip)"
case "$c1" in *"xcat.payload"*) bad "compress no temp-name leak" "leaked temp name" ;; *) ok "compress no temp-name leak" ;; esac

# verify reads back (options come before the file)
out=$(run --verify "$FILE5" 2>&1); assert_contains "verify shows content" "$out" "line1"

# options placed after the file are rejected with a clear message
out=$(run "$FILE5" --verify 2>&1); rc=$?
assert_rc "reject option after file rc" 2 $rc
assert_contains "reject option after file msg" "$out" "options must come before"

# version / help
XCAT_VERSION=$(grep -m1 '^VERSION=' "$XCAT" | sed -e 's/^VERSION=//' -e 's/"//g')
assert_contains "version string" "$(run -V)" "xcat $XCAT_VERSION"
assert_contains "help usage" "$(run -h)" "Usage: xcat"

# unknown option
run --bogus 2>/dev/null; assert_rc "unknown long option rc" 2 $?

# --- self-update (hermetic: a file:// "remote", no network) ------------------
extract_ver() { grep -m1 '^VERSION=' "$1" | sed -e 's/^VERSION=//' -e 's/"//g'; }

if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
  # A fake newer remote, and a throwaway installed copy to update in place.
  REMOTE="$WORK/remote-xcat"
  sed 's/^VERSION=.*/VERSION="9.9.9"/' "$XCAT" > "$REMOTE"
  INST="$WORK/inst/xcat"; mkdir -p "$WORK/inst"; cp "$XCAT" "$INST"; chmod +x "$INST"

  # --check-update reports the newer version and does NOT modify the file
  out=$(XCAT_UPDATE_URL="file://$REMOTE" "$INST" --check-update 2>&1); rc=$?
  assert_rc "check-update rc" 0 $rc
  assert_contains "check-update reports newer" "$out" "9.9.9"
  assert_contains "check-update says available" "$out" "update available"
  assert_eq "check-update leaves file" "$XCAT_VERSION" "$(extract_ver "$INST")"

  # --update installs the new version in place and keeps it executable
  out=$(XCAT_UPDATE_URL="file://$REMOTE" "$INST" --update 2>&1); rc=$?
  assert_rc "update rc" 0 $rc
  assert_eq "update replaced version" "9.9.9" "$(extract_ver "$INST")"
  if [ -x "$INST" ]; then ok "update preserves +x"; else bad "update preserves +x"; fi

  # the source-of-truth script under test is never touched
  assert_eq "repo xcat untouched" "$XCAT_VERSION" "$(extract_ver "$XCAT")"

  # --update is a no-op when the remote is not newer
  SAME="$WORK/same-xcat"; cp "$INST" "$SAME"   # both are 9.9.9 now
  out=$(XCAT_UPDATE_URL="file://$SAME" "$INST" --update 2>&1); rc=$?
  assert_rc "update up-to-date rc" 0 $rc
  assert_contains "update up-to-date msg" "$out" "already up to date"
else
  note "skipping self-update tests (no curl/wget)"
fi

# ============================================================================
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
