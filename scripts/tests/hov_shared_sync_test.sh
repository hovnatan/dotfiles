#!/usr/bin/env bash
# check.sh runs-on: Darwin
#
# hov_shared_sync_test.sh -- end-to-end checks for
# scripts/macos/hov_shared_sync.sh. A throwaway HOME, where rclone's remote
# "dropbox" is a folder beside it; stubs record what would go to osascript
# and launchctl. Needs rclone; a few seconds.
#
#   refused    no remote, or no setup yet: said, nothing made
#   setup      both sides' files on both sides, the agent loaded
#   sync       a new, a changed and a deleted file, each way
#   conflict   a file changed on both sides is kept twice
#   overlap    a sync that finds another running leaves, which is no failure
#   deletions  most files gone on one side: stopped, the other side keeps
#              them, one notification; "syncing again" once it is mended;
#              `force` lets the deletions through
set -uo pipefail

command -v rclone >/dev/null || {
  echo "hov_shared_sync_test.sh: rclone not on PATH (nix/packages.nix)" >&2
  exit 1
}

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
trap drop_work EXIT
H=$WORK/home
MINE=$H/hov-shared
THEIRS=$WORK/dropbox
NOTES=$WORK/notifications
mkdir -p "$H" "$THEIRS" "$WORK/bin"
: >"$NOTES"
printf '#!/bin/sh\necho "$7: $8" >>"%s"\n' "$NOTES" >"$WORK/bin/osascript"
printf '#!/bin/sh\necho "$*" >>"%s"\n[ "$1" != print ]\n' "$WORK/launchctl" >"$WORK/bin/launchctl"
chmod +x "$WORK"/bin/*

run() {
  HOME=$H RCLONE_CONFIG=$WORK/rclone.conf PATH="$WORK/bin:$PATH" "$REPO/scripts/macos/hov_shared_sync.sh" "$@" >"$WORK/out" 2>&1
}
# check <what> <command...>
check() {
  local what=$1
  shift
  if "$@"; then pass "$what"; else fail "$what: $(tail -n 5 "$WORK/out")"; fi
}
same() { diff -r -x .DS_Store "$MINE" "$THEIRS" >>"$WORK/out" 2>&1; }

: >"$WORK/rclone.conf"
run
check "refused: a sync before setup" grep -q 'not set up on this machine' "$WORK/out"
run setup
check "refused: setup without the remote" grep -q "no remote 'dropbox:'" "$WORK/out"
check "refused: no folder made" [ ! -e "$MINE" ]

printf '[dropbox]\ntype = alias\nremote = %s\n' "$THEIRS" >"$WORK/rclone.conf"
mkdir -p "$MINE" "$THEIRS/sub"
echo mine >"$MINE/mine.md"
echo theirs >"$THEIRS/sub/a (10:2:2026).md"
for n in 1 2 3 4; do echo "$n" >"$THEIRS/$n.md"; done
check "setup passes" run setup
check "setup: both sides hold every file" same
check "setup: 6 files" [ "$(find "$MINE" -type f | wc -l)" -eq 6 ]
check "setup: the agent is loaded" grep -q "^bootstrap gui/$(id -u) .*com.hovnatan.hov-shared-sync.plist" "$WORK/launchctl"

echo new >"$MINE/new.md"
echo changed and longer >"$THEIRS/1.md"
rm "$MINE/2.md"
check "sync passes" run
check "sync: both sides are the same" same
check "sync: the new file is there" [ -f "$THEIRS/new.md" ]
check "sync: the change is here" grep -q changed "$MINE/1.md"
check "sync: the deleted file is gone there" [ ! -e "$THEIRS/2.md" ]
check "sync: each is a line in the log" [ "$(grep -cE ' (new|1|2)\.md: ' "$H"/.dotfiles/.logs/*_hov_shared_sync/events.log)" -ge 3 ]

echo here, one version >"$MINE/3.md"
echo there, quite another version >"$THEIRS/3.md"
check "conflict: the sync passes" run
check "conflict: both versions are on both sides" [ "$(cat "$THEIRS"/3.md.conflict* | sort | tr '\n' ' ')" = "here, one version there, quite another version " ]
check "conflict: both sides are the same" same

listing=$(ls "$H"/.local/state/hov-shared-sync/*.path1.lst)
lock=${listing%.path1.lst}.lck
printf '{"Session":"x","PID":"1","TimeRenewed":"%s","TimeExpires":"2099-01-01T00:00:00Z"}' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$lock"
check "overlap: a sync beside another one leaves" run
check "overlap: and says so" grep -q 'another sync is running' "$WORK/out"
check "overlap: no notification" [ ! -s "$NOTES" ]
rm "$lock"

mkdir "$WORK/aside"
mv "$MINE"/*.md "$MINE"/*.conflict* "$WORK/aside/"
before=$(find "$THEIRS" -type f | wc -l)
run && fail "deletions: a sync with most files gone passed" || pass "deletions: the sync is stopped"
run
check "deletions: the other side keeps its files" [ "$(find "$THEIRS" -type f | wc -l)" -eq "$before" ]
check "deletions: one notification for two failures" [ "$(grep -c 'sync failed' "$NOTES")" = 1 ]
check "deletions: it says what to do" grep -q 'sync failed: more than half .* force$' "$NOTES"
mv "$WORK"/aside/* "$MINE/"
check "deletions: passes once the files are back" run
check "deletions: and says so" grep -q 'syncing again' "$NOTES"
rm "$MINE"/*.md "$MINE"/*.conflict*
check "deletions: force lets them through" run force
check "deletions: both sides are the same" same

finish
