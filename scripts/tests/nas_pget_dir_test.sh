#!/usr/bin/env bash
#
# nas_pget_dir_test.sh -- checks for scripts/nas_pget_dir.sh, which pulls a
# folder from the NAS. No NAS and no network, but a real lftp: an ssh of the
# test's own is first on PATH and runs the machine's sftp-server, so lftp
# lists, mirrors and pgets from a local folder as it would from the NAS.
#
#   show [x]/  a's [1080p].mkv 20 MB, it's "x".txt 5 kB, empty/,
#              Season 1/  ep 01.mkv 41 MB, ep 02.mkv 30 MB, extra.mkv 17 MB,
#                         ep 01.srt 3 B
#
#   NAS_PGET_BLOCK_MB=8, so a file under 17 MiB is one block.
#
#   fresh        the copy equals the source, empty folder and the names with
#                quotes and brackets included; the files over one block in
#                path order through nas_pget.sh, the rest not; the run in the
#                event log
#   again        a second run fetches nothing
#   interrupted  a large file the NAS will not read: status 1, the files
#                before it there; readable again, the next run finishes
#   refusals     a symlink in the folder, a file in place of the folder, a
#                folder the NAS does not have:
#                status 1 and nothing fetched
#   arguments    none: status 2
#
# Needs lftp (nix/packages.nix) and an sftp-server (OpenSSH).
#
# Exit 0 = all passed; a failed check prints the output it looked at.

set -uo pipefail

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/scripts/nas_pget_dir.sh"
WORK=$(mktemp -d)
trap drop_work EXIT
OUT="$WORK/out"
NAS="$WORK/nas"
SHOW="$NAS/show [x]"
URL="sftp://u@nas:22$SHOW"

fail() {
  log "FAIL $*"
  sed 's/^/    | /' "$OUT"
  failures=$((failures + 1))
}

command -v lftp >/dev/null || {
  echo "lftp not found: it is in nix/packages.nix" >&2
  exit 1
}
server=
for c in "$HOME/.nix-profile/libexec/sftp-server" /usr/libexec/sftp-server \
  /usr/lib/openssh/sftp-server /usr/libexec/openssh/sftp-server; do
  [ -x "$c" ] && server=$c && break
done
[ -n "$server" ] || {
  echo "no sftp-server found: install OpenSSH (nixpkgs#openssh)" >&2
  exit 1
}

mkdir -p "$WORK/bin" "$WORK/home" "$SHOW/Season 1" "$SHOW/empty"
printf '#!/bin/sh\nexec %s\n' "$server" >"$WORK/bin/ssh"
chmod +x "$WORK/bin/ssh"
head -c 20000000 /dev/urandom >"$SHOW/a's [1080p].mkv"
head -c 5000 /dev/urandom >"$SHOW/it's \"x\".txt"
head -c 41000000 /dev/urandom >"$SHOW/Season 1/ep 01.mkv"
head -c 30000000 /dev/urandom >"$SHOW/Season 1/ep 02.mkv"
head -c 17000000 /dev/urandom >"$SHOW/Season 1/extra.mkv"
echo hi >"$SHOW/Season 1/ep 01.srt"

# get [url]: nas_pget_dir.sh for the show (or the URL) into a new $DEST; output in
# $OUT, status in $rc
get() {
  DEST=$(mktemp -d "$WORK/dest.XXXX")
  again "$@"
}
# again [url]: the same, into the same $DEST
again() {
  env HOME="$WORK/home" PATH="$WORK/bin:$PATH" NAS_PGET_BLOCK_MB=8 \
    "$SCRIPT" "${1:-$URL}" "$DEST" >"$OUT" 2>&1
  rc=$?
}
expect() {
  if [ "$rc" -eq "$1" ]; then pass "$2: status $1"; else fail "$2: status $rc, expected $1"; fi
}
says() {
  if grep -qF -- "$1" "$OUT"; then pass "$2"; else fail "$2: output lacks '$1'"; fi
}
complete() {
  if diff -r "$SHOW" "$DEST/show [x]" >/dev/null; then
    pass "$1: the copy equals the source"
  else
    fail "$1: the copy differs: $(diff -rq "$SHOW" "$DEST/show [x]" | tr '\n' ' ')"
  fi
}
nothing_fetched() {
  if [ -z "$(ls -A "$DEST")" ]; then pass "$1: nothing fetched"; else fail "$1: fetched $(ls -A "$DEST")"; fi
}

# --- fresh, again -----------------------------------------------------------------

get "$URL/"
expect 0 fresh
complete fresh
order=$(sed -n 's/^[^ ]* \[[0-9]*\/[0-9]*\] //p' "$OUT" | tr '\n' ';')
if [ "$order" = "Season 1/ep 01.mkv;Season 1/ep 02.mkv;a's [1080p].mkv;" ]; then
  pass "fresh: the files over one block, and only they, through nas_pget.sh in path order"
else
  fail "fresh: nas_pget.sh was run for: $order"
fi
if grep -qF "done: $DEST/show [x]" "$WORK"/home/.dotfiles/.logs/*_nas_pget_dir/events.log; then
  pass "fresh: the run is in the event log"
else
  fail "fresh: no done line in the event log"
fi

again
expect 0 again
if [ "$(grep -c "already complete" "$OUT")" = 3 ] && ! grep -q "block \[" "$OUT"; then
  pass "again: every large file already complete, no block fetched"
else
  fail "again: fetched something"
fi
complete again

# --- interrupted ------------------------------------------------------------------

chmod 000 "$SHOW/Season 1/ep 02.mkv"
get
chmod 644 "$SHOW/Season 1/ep 02.mkv"
expect 1 interrupted
says "nas_pget.sh failed on Season 1/ep 02.mkv: run the same command again" \
  "interrupted: names the file and how to carry on"
if cmp -s "$SHOW/Season 1/ep 01.mkv" "$DEST/show [x]/Season 1/ep 01.mkv" \
  && [ ! -e "$DEST/show [x]/a's [1080p].mkv" ]; then
  pass "interrupted: the file before it is there, the one after not"
else
  fail "interrupted: not stopped at the failing file"
fi
again
expect 0 resumed
complete resumed

# --- refusals ---------------------------------------------------------------------

ln -s "a's [1080p].mkv" "$SHOW/link.mkv"
get
rm "$SHOW/link.mkv"
expect 1 symlink
says "not a file or folder" "symlink: says so"
nothing_fetched symlink

get "$URL/a's [1080p].mkv"
expect 1 "a file"
says "is not a folder" "a file: says so"
nothing_fetched "a file"

get "sftp://u@nas:22$NAS/absent"
expect 1 "not on the NAS"
says "could not list $NAS/absent" "not on the NAS: says so"
nothing_fetched "not on the NAS"

# --- arguments --------------------------------------------------------------------

"$SCRIPT" >"$OUT" 2>&1
rc=$?
expect 2 "no arguments"

finish
