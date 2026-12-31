#!/usr/bin/env bash
# hov_shared_sync_test.sh -- end-to-end checks for
# scripts/hov_shared_sync.sh. A throwaway HOME, where rclone's remote
# "dropbox" is a folder beside it; stubs record what would go to osascript,
# curl (Pushover), launchctl and systemctl. Needs rclone; a few seconds.
#
#   refused    no remote, or no setup yet: said, nothing made
#   setup      both sides' files on both sides, the agent loaded
#   sync       a new, a changed and a deleted file, each way
#   conflict   a file changed on both sides is kept twice
#   overlap    a sync that finds another running leaves, which is no failure
#   outage     Dropbox answers with its error page: one failed sync is not told,
#              the second is, by the page's title, not its HTML
#   deletions  most files gone on one side: stopped, the other side keeps
#              them, one notification; "syncing again" once it is mended;
#              `force` lets the deletions through
#   offline    a notification not delivered is sent by the next sync; a
#              failure over before that is not told at all
#   emptied    a side with no files at all: stopped, `setup` brings them back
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
cat >"$WORK/bin/osascript" <<STUB
#!/bin/sh
[ ! -e "$WORK/offline" ] || exit 1
echo "\$7: \$8" >>"$NOTES"
STUB
cat >"$WORK/bin/curl" <<STUB
#!/bin/sh
[ ! -e "$WORK/offline" ] || exit 6
for arg; do
  case \$arg in title=*) title=\${arg#*=} ;; message=*) message=\${arg#*=} ;; esac
done
case "\$*" in
  *"token=a-token "*"user=a-user "*https://api.pushover.net/1/messages.json) echo "\$title: \$message" >>"$NOTES" ;;
  *) exit 22 ;;
esac
STUB
printf '#!/bin/sh\necho "$*" >>"%s"\n[ "$1" != print ]\n' "$WORK/launchctl" >"$WORK/bin/launchctl"
printf '#!/bin/sh\necho "$*" >>"%s"\n' "$WORK/systemctl" >"$WORK/bin/systemctl"
printf '#!/bin/sh\ncat "%s"\n' "$WORK/linger" >"$WORK/bin/loginctl"
echo yes >"$WORK/linger"
chmod +x "$WORK"/bin/*

run() {
  HOME=$H RCLONE_CONFIG=$WORK/rclone.conf PATH="$WORK/bin:$PATH" "$REPO/scripts/hov_shared_sync.sh" "$@" >"$WORK/out" 2>&1
}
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
if [ "$(uname)" = Linux ]; then
  echo no >"$WORK/linger"
  run setup
  check "refused: setup without lingering" grep -q 'enable-linger' "$WORK/out"
  echo yes >"$WORK/linger"
  run setup
  check "refused: setup without Pushover's credentials" grep -q 'pushover/token and user are missing' "$WORK/out"
  mkdir -p "$H/.config/pushover"
  echo a-token >"$H/.config/pushover/token"
  echo a-user >"$H/.config/pushover/user"
fi
mkdir -p "$MINE" "$THEIRS/sub"
echo mine >"$MINE/mine.md"
echo theirs >"$THEIRS/sub/a (10:2:2026).md"
for n in 1 2 3 4; do echo "$n" >"$THEIRS/$n.md"; done
check "setup passes" run setup
check "setup: both sides hold every file" same
check "setup: 6 files" [ "$(find "$MINE" -type f | wc -l)" -eq 6 ]
if [ "$(uname)" = Darwin ]; then
  loaded=(grep -q "^bootstrap gui/$(id -u) .*com.hovnatan.hov-shared-sync.plist" "$WORK/launchctl")
else
  loaded=(grep -q '^--user enable --now .*/hov-shared-sync.timer$' "$WORK/systemctl")
fi
check "setup: it is scheduled" "${loaded[@]}"

cat >"$WORK/bin/rclone" <<STUB
#!/bin/sh
if [ "\$1" = bisync ] && [ ! -e "$WORK/failed_once" ]; then
  : >"$WORK/failed_once"
  echo "2026/12/29 12:06:38 ERROR : Bisync aborted. Must run --resync to recover."
  exit 7
fi
exec "$(command -v rclone)" "\$@"
STUB
chmod +x "$WORK/bin/rclone"
check "setup: tries again where a file changed under it" run setup
check "setup: it had failed once" grep -q ' FAIL ' "$WORK/out"
rm "$WORK/bin/rclone"
rm "$H"/.dotfiles/.logs/*/*_bisync.log
check "setup: one failure is not told" [ ! -s "$NOTES" ]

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
run setup && fail "overlap: setup passed without its sync" || pass "overlap: setup says it did not sync"
rm "$lock"

cat >"$WORK/bin/rclone" <<STUB
#!/bin/sh
[ "\$1" = bisync ] || exec "$(command -v rclone)" "\$@"
cat <<PAGE
2026/12/30 19:40:34 INFO  : Building Path1 and Path2 listings
2026/12/30 19:40:34 ERROR : sub: error reading destination directory: <!DOCTYPE html>
<html>
<head><meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<title>Dropbox - 500</title>
</head>
</html>
2026/12/30 19:40:35 ERROR : Bisync aborted. Error is retryable without --resync due to --resilient mode.
PAGE
exit 1
STUB
chmod +x "$WORK/bin/rclone"
run && fail "outage: the sync passed" || pass "outage: the sync fails"
check "outage: one failure is in the log" grep -q ' FAIL ' "$WORK/out"
check "outage: and is not told" [ ! -s "$NOTES" ]
run
check "outage: the second is, with Dropbox's error" \
  grep -q 'hov-shared: sync failed: sub: error reading destination directory: Dropbox error 500$' "$NOTES"
check "outage: and no HTML" [ "$(grep -c '<' "$NOTES")" = 0 ]
run
check "outage: and the third is not" [ "$(grep -c 'sync failed' "$NOTES")" = 1 ]
rm "$WORK/bin/rclone" "$H"/.dotfiles/.logs/*/*_bisync.log
check "outage: the sync passes once it is over" run
check "outage: and says so" grep -q 'syncing again' "$NOTES"
: >"$NOTES"

mkdir "$WORK/aside"
mv "$MINE"/*.md "$MINE"/*.conflict* "$WORK/aside/"
before=$(find "$THEIRS" -type f | wc -l)
run && fail "deletions: a sync with most files gone passed" || pass "deletions: the sync is stopped"
run
check "deletions: the other side keeps its files" [ "$(find "$THEIRS" -type f | wc -l)" -eq "$before" ]
check "deletions: one notification for two failures" [ "$(grep -c 'sync failed' "$NOTES")" = 1 ]
check "deletions: rclone's output is kept once for two failures" [ "$(find "$H/.dotfiles/.logs" -name '*_bisync.log' | wc -l)" -eq 1 ]
check "deletions: it says what to do" grep -q 'sync failed: more than half .* force$' "$NOTES"
mv "$WORK"/aside/* "$MINE/"
check "deletions: passes once the files are back" run
check "deletions: and says so" grep -q 'syncing again' "$NOTES"

: >"$NOTES"
mv "$MINE"/*.md "$MINE"/*.conflict* "$WORK/aside/"
: >"$WORK/offline"
run
run
check "offline: the log says it was not delivered" grep -q 'ERROR .*sync failed' "$WORK/out"
rm "$WORK/offline"
run
run
check "offline: told once by the next sync" [ "$(grep -c 'sync failed' "$NOTES")" = 1 ]
mv "$WORK"/aside/* "$MINE/"
: >"$WORK/offline"
run
rm "$WORK/offline"
run
run
check "offline: so is the recovery" [ "$(grep -c 'syncing again' "$NOTES")" = 1 ]
: >"$NOTES"
mv "$MINE"/*.md "$MINE"/*.conflict* "$WORK/aside/"
: >"$WORK/offline"
run
run
rm "$WORK/offline"
mv "$WORK"/aside/* "$MINE/"
check "offline: the sync passes again" run
check "offline: a failure nobody was told of is not told as over" [ ! -s "$NOTES" ]

rm "$MINE"/*.md "$MINE"/*.conflict*
check "deletions: force lets them through" run force
check "deletions: both sides are the same" same
rm -r "${MINE:?}"/*
run
check "emptied: says how to bring the files back" grep -q 'no files left.* setup' "$WORK/out"
check "emptied: setup does" run setup
check "emptied: both sides are the same" same

finish
