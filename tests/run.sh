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

# Pretend to be an X11 session so xclip is the natural autodetected backend,
# and keep the test run from ever reaching the network for update checks.
export DISPLAY=:99
unset WAYLAND_DISPLAY
export XCAT_NO_UPDATE_CHECK=1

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

sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }

# make_release DIR VERSION [CHECKSUM]: lay out a fake release directory the way
# GitHub serves it (xcat + xcat.sha256). CHECKSUM overrides the real hash;
# pass "none" to omit the checksum file.
make_release() {
  mkdir -p "$1"
  sed "s/^VERSION=.*/VERSION=\"$2\"/" "$XCAT" > "$1/xcat"
  case "${3:-}" in
    none) rm -f "$1/xcat.sha256" ;;
    "")   printf '%s  xcat\n' "$(sha256 "$1/xcat")" > "$1/xcat.sha256" ;;
    *)    printf '%s  xcat\n' "$3" > "$1/xcat.sha256" ;;
  esac
}

if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
  # A fake newer release, and a throwaway installed copy to update in place.
  REL="$WORK/rel"; make_release "$REL" 9.9.9
  INST="$WORK/inst/xcat"; mkdir -p "$WORK/inst"; cp "$XCAT" "$INST"; chmod +x "$INST"
  export XCAT_UPDATE_BASE="file://$REL"

  # tampered checksum: --update refuses and leaves the file alone
  BADREL="$WORK/badrel"; make_release "$BADREL" 9.9.9 "$(printf '0%.0s' {1..64})"
  out=$(XCAT_UPDATE_BASE="file://$BADREL" "$INST" --update 2>&1); rc=$?
  assert_rc "update bad checksum rc" 1 $rc
  assert_contains "update bad checksum msg" "$out" "checksum mismatch"
  assert_eq "update bad checksum leaves file" "$XCAT_VERSION" "$(extract_ver "$INST")"

  # missing checksum file: fail closed
  NOSUM="$WORK/nosum"; make_release "$NOSUM" 9.9.9 none
  out=$(XCAT_UPDATE_BASE="file://$NOSUM" "$INST" --update 2>&1); rc=$?
  assert_rc "update missing checksum rc" 1 $rc
  assert_eq "update missing checksum leaves file" "$XCAT_VERSION" "$(extract_ver "$INST")"

  # --check-update reports the newer version and does NOT modify the file
  out=$("$INST" --check-update 2>&1); rc=$?
  assert_rc "check-update rc" 0 $rc
  assert_contains "check-update reports newer" "$out" "9.9.9"
  assert_contains "check-update says available" "$out" "update available"
  assert_eq "check-update leaves file" "$XCAT_VERSION" "$(extract_ver "$INST")"

  # --update installs the new version in place and keeps it executable
  out=$("$INST" --update 2>&1); rc=$?
  assert_rc "update rc" 0 $rc
  assert_eq "update replaced version" "9.9.9" "$(extract_ver "$INST")"
  if [ -x "$INST" ]; then ok "update preserves +x"; else bad "update preserves +x"; fi

  # the source-of-truth script under test is never touched
  assert_eq "repo xcat untouched" "$XCAT_VERSION" "$(extract_ver "$XCAT")"

  # --update is a no-op when the remote is not newer
  out=$("$INST" --update 2>&1); rc=$?   # installed copy is 9.9.9 now
  assert_rc "update up-to-date rc" 0 $rc
  assert_contains "update up-to-date msg" "$out" "already up to date"

  # no staging files left behind next to the installed copy
  leftovers=$(find "$WORK/inst" -name '.xcat.update.*' | wc -l | tr -d ' ')
  assert_eq "update leaves no staging files" "0" "$leftovers"

  # versions compare numerically: 1.10.0 is newer than 1.9.0 (not a string compare)
  make_release "$WORK/rel110" 1.10.0
  sed 's/^VERSION=.*/VERSION="1.9.0"/' "$XCAT" > "$INST"; chmod 0700 "$INST"
  out=$(XCAT_UPDATE_BASE="file://$WORK/rel110" "$INST" --update 2>&1); rc=$?
  assert_rc "update 1.9.0 -> 1.10.0 rc" 0 $rc
  assert_eq "update 1.9.0 -> 1.10.0 installed" "1.10.0" "$(extract_ver "$INST")"
  assert_eq "update keeps file mode" "700" "$(stat -c '%a' "$INST" 2>/dev/null || stat -f '%Lp' "$INST")"

  # never downgrade: an older release is not offered or installed
  make_release "$WORK/relold" 1.2.0
  out=$(XCAT_UPDATE_BASE="file://$WORK/relold" "$INST" --check-update 2>&1)
  assert_contains "older release: check says up to date" "$out" "up to date"
  out=$(XCAT_UPDATE_BASE="file://$WORK/relold" "$INST" --update 2>&1)
  assert_eq "older release: not installed" "1.10.0" "$(extract_ver "$INST")"

  # no release published yet: a clear message, not "could not reach"
  out=$(XCAT_UPDATE_BASE="file://$WORK/norelease" "$INST" --check-update 2>&1); rc=$?
  assert_rc "no release rc" 1 $rc
  assert_contains "no release msg" "$out" "no published release"
  unset XCAT_UPDATE_BASE
else
  note "skipping self-update tests (no curl/wget)"
fi

# every network fetch is time-limited (regression: curl had no timeout)
FAKENET="$WORK/fakenet"; mkdir -p "$FAKENET"
cat > "$FAKENET/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CURL_LOG"; exit 7
STUB
chmod +x "$FAKENET/curl"
export CURL_LOG="$WORK/curl.log"; : > "$CURL_LOG"
PATH="$FAKENET:$PATH" run --check-update >/dev/null 2>&1
assert_contains "curl gets --max-time" "$(cat "$CURL_LOG")" "--max-time"
assert_contains "curl gets --connect-timeout" "$(cat "$CURL_LOG")" "--connect-timeout"
assert_contains "updates come from a release" "$(cat "$CURL_LOG")" "/releases/latest/download/xcat"

# --- --tee (regression: printed nothing) ------------------------------------
: > "$XCAT_CLIP"; out=$(run -q --tee "$FILE5")
assert_eq "tee prints payload" "$(cat "$FILE5")" "$out"
assert_eq "tee copies payload" "$(cat "$FILE5")" "$(clip)"

# --- '--' ends options (regression: dash-named files were rejected) ---------
DASHF="$WORK/-dash.txt"; printf 'dashy\n' > "$DASHF"
: > "$XCAT_CLIP"; (cd "$WORK" && "$XCAT" -q -- -dash.txt); rc=$?
assert_rc "-- with dash-named file rc" 0 $rc
assert_eq "-- with dash-named file copied" "dashy" "$(clip)"
(cd "$WORK" && "$XCAT" -q -dash.txt) >/dev/null 2>&1; rc=$?
assert_rc "dash-named file without -- still parsed as option" 2 $rc

# --- '-' alongside files means stdin (regression: "file not found: -") -----
: > "$XCAT_CLIP"; printf 'fromstdin\n' | run -q - "$A"; rc=$?
assert_rc "stdin + file rc" 0 $rc
got=$(clip)
assert_contains "stdin + file has stdin label" "$got" "<stdin>"
assert_contains "stdin + file has stdin data" "$got" "fromstdin"
assert_contains "stdin + file has file data" "$got" "AAA"
printf 'x\n' | run -q - - 2>/dev/null; assert_rc "stdin twice rejected" 2 $?

# --- backend autodetection follows the session -------------------------------
cat > "$BIN/wl-copy" <<'STUB'
#!/usr/bin/env bash
cat > "$XCAT_CLIP.wl"
STUB
chmod +x "$BIN/wl-copy"
out=$(WAYLAND_DISPLAY=wayland-0 run -v "$A" 2>&1)
assert_contains "wayland session prefers wl-copy" "$out" "using backend: wl-copy"
out=$(run -v "$A" 2>&1)
assert_contains "x11-only session uses xclip" "$out" "using backend: xclip"
rm -f "$BIN/wl-copy"

out=$(env -u DISPLAY -u WAYLAND_DISPLAY "$XCAT" "$A" 2>&1); rc=$?
assert_rc "no display: no backend rc" 1 $rc
assert_contains "no display: explains why" "$out" "no graphical display"
: > "$XCAT_CLIP"; env -u DISPLAY "$XCAT" -q --backend=xclip "$A"; rc=$?
assert_rc "no display: --backend override honoured" 0 $rc
assert_eq "no display: override copies" "AAA" "$(clip)"

# --- WSL clip.exe receives UTF-16LE with a BOM (regression: mojibake) --------
if command -v iconv >/dev/null 2>&1; then
  cat > "$BIN/clip.exe" <<'STUB'
#!/usr/bin/env bash
cat > "$XCAT_CLIP.win"
STUB
  chmod +x "$BIN/clip.exe"
  UTF="$WORK/utf.txt"; printf 'héllo ✓\n' > "$UTF"
  run -q --backend=clip.exe "$UTF"; rc=$?
  assert_rc "clip.exe copy rc" 0 $rc
  assert_eq "clip.exe gets a UTF-16LE BOM" "fffe" "$(head -c2 "$XCAT_CLIP.win" | od -An -tx1 | tr -d ' \n')"
  assert_eq "clip.exe payload round-trips" "$(cat "$UTF")" "$(tail -c +3 "$XCAT_CLIP.win" | iconv -f UTF-16LE -t UTF-8)"
  rm -f "$BIN/clip.exe"
else
  note "skipping clip.exe tests (no iconv)"
fi

# Context exports and Git integration
repo="$WORK/project"
mkdir -p "$repo/src/nested" "$repo/vendor"
git init -q "$repo"
printf 'vendor/\n*.local\n' > "$repo/.gitignore"
printf 'skip.py\n' > "$repo/src/.gitignore"
printf 'ignored\n' > "$repo/vendor/bad.py"
printf 'ignored\n' > "$repo/src/skip.py"
printf 'ignored\n' > "$repo/private.local"
printf 'hidden\n' > "$repo/.env"
printf 'other\n' > "$repo/src/nested/notes.txt"
py="$repo/src/nested/my app.py"
printf 'one\ntwo\n' > "$py"
ln -s "$repo" "$repo/src/loop"
run -q --recursive --gitignore --types=py "$repo"
assert_eq "nested Git ignores, spaces, types and symlinks" "$py"$'\none\ntwo' "$(clip)"
run -q --markdown -L 2: "$py"
assert_eq "range before Markdown" $'```python\ntwo\n```' "$(clip)"
printf '```' | run -q --markdown
assert_eq "longer fence and no final newline" $'````text\n```\n````' "$(clip)"
run -q --markdown "$py" "$A"
assert_contains "multiple labelled fences" "$(clip)" "### $A"
out=$(printf '12345' | run -q --tokens --tee 2>"$WORK/count")
assert_eq "tokens keeps stdout clean" "12345" "$out"
assert_contains "estimate rounds up" "$(cat "$WORK/count")" "~2 tokens"
out=$(printf 'API_KEY=example\nAuthorization: Bearer abc\nkeep\n' | run -q --tee --redact)
assert_eq "redacted stdout" $'API_KEY=[REDACTED]\nAuthorization: [REDACTED]\nkeep' "$out"
assert_eq "redacted clipboard" "$out" "$(clip)"
printf '{"password":"example"}\n' | run -q --redact --compress
assert_eq "mask before compression" '{"password":[REDACTED]' "$(clip | base64 -d | gzip -d)"
git -C "$repo" add src
git -C "$repo" -c user.name=Test -c user.email=test@example.org commit -qm base
printf 'three\n' >> "$py"
git -C "$repo" add src
printf 'four\n' >> "$py"
(cd "$repo" && run -q --diff --markdown src)
assert_contains "unstaged diff" "$(clip)" "+four"
assert_contains "diff syntax" "$(clip)" '```diff'
(cd "$repo" && run -q --diff --staged)
assert_eq "staged only" "$(git -C "$repo" diff --cached)" "$(clip)"
before=$(clip)
(cd "$repo" && run -q --diff vendor 2>/dev/null)
assert_rc "empty diff fails" 1 $?
assert_eq "empty diff preserves clipboard" "$before" "$(clip)"
run -q --diff -L 1:3 2>/dev/null
assert_rc "reject diff plus ranges" 2 $?
run -q --staged 2>/dev/null
assert_rc "reject standalone staged" 2 $?

# ============================================================================
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
