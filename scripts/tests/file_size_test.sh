#!/usr/bin/env bash
#
# file_size_test.sh -- checks for scripts/check_file_size.sh (check.sh's
# `size`) and the pre-commit hook (scripts/git-hooks/pre-commit) that runs
# it, in a throwaway repo holding copies of both. About 2 s.
#
#   rules        the check on the repo's index, its list rewritten per case
#     limit       20,000 bytes passes, 20,001 fails with how to split it
#     pinned      over its pin fails; shrunk but still over passes;
#                 under the limit fails until its line goes
#     exempt      any size passes
#     list        a line naming no tracked file, a duplicate, or a bad line
#                 fails
#     index       an unstaged oversize edit passes; staged, it fails; the list
#                 counts as staged, not as edited
#
#   hook         commits in the throwaway repo
#     stopped     an oversize file: the commit is stopped with the advice,
#                 HEAD left where it was
#     lands       a small file goes straight through
#     -a          an oversize edit committed with -a is stopped
#     paths       `git commit <small>` lands though a big file is staged:
#                 the check reads the index being committed
#     fast        a commit takes under 3 s
#     log         each commit is noted in the day's event log
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)

trap drop_work EXIT

H="$WORK/home"
R="$WORK/repo"
LIST="$R/scripts/file_size_limits.txt"
mkdir -p "$H" "$R/scripts/lib" "$R/scripts/git-hooks"

# env -i keeps the caller's git environment and HOME out: the hook's event
# log goes to $H/.dotfiles/.logs.
g() { env -i HOME="$H" PATH="$PATH" GIT_CONFIG_NOSYSTEM=1 git -C "$R" "$@"; }

cp "$REPO/scripts/check.sh" "$REPO/scripts/check_file_size.sh" \
  "$REPO/scripts/prune_logs.sh" "$R/scripts/"
cp "$REPO/scripts/lib/event_log.sh" "$R/scripts/lib/"
cp "$REPO/scripts/git-hooks/pre-commit" "$R/scripts/git-hooks/"
: >"$LIST"

# bytes <n> <file>: a file of n bytes.
bytes() { head -c "$1" /dev/zero | tr '\0' a >"$R/$2"; }

g init -q -b main
g config user.email test@example.com
g config user.name test
g config core.hooksPath scripts/git-hooks
g add -A
g commit -q --no-verify -m base

# --- rules --------------------------------------------------------------------

# check <pass|fail> <what> [text the output must hold]: the check on the
# repo's index, staging everything first unless NOSTAGE is set.
check() {
  local want=$1 what=$2 text=${3:-} got=pass
  [ -n "${NOSTAGE:-}" ] || g add -A
  env -i HOME="$H" PATH="$PATH" "$R/scripts/check_file_size.sh" >"$WORK/out" 2>&1 || got=fail
  if [ "$got" != "$want" ]; then
    fail "rules $what: want $want, got $got: $(cat "$WORK/out")"
  elif [ -n "$text" ] && ! grep -qF -- "$text" "$WORK/out"; then
    fail "rules $what: no '$text' in: $(cat "$WORK/out")"
  else
    pass "rules $what: $want"
  fi
}

bytes 20000 edge.txt
check pass "limit: 20,000 bytes"
bytes 20001 edge.txt
check fail "limit: 20,001 bytes" "How to split"
rm "$R/edge.txt"

bytes 30000 big.txt
echo "30000 big.txt" >"$LIST"
check pass "pinned: at its pin"
bytes 30001 big.txt
check fail "pinned: past its pin" "grown past its pin of 30000"
bytes 25000 big.txt
check pass "pinned: shrunk, still over"
bytes 100 big.txt
check fail "pinned: under the limit" "delete its line"
rm "$R/big.txt"

bytes 90000 blob.bin
echo "exempt blob.bin" >"$LIST"
check pass "exempt: 90,000 bytes"
rm "$R/blob.bin"

echo "exempt gone.bin" >"$LIST"
check fail "list: names no tracked file" "which is not tracked"
printf '30000 x.txt\n30000 x.txt\n' >"$LIST"
bytes 30000 x.txt
check fail "list: a duplicate" "listed twice"
rm "$R/x.txt"
echo "lots huge.txt" >"$LIST"
check fail "list: a bad line" "not \"<bytes> <path>\""
: >"$LIST"

bytes 100 small.txt
g add -A
bytes 30000 small.txt
NOSTAGE=1 check pass "index: an unstaged oversize edit"
check fail "index: staged" "small.txt: 30000 bytes"
echo "30000 small.txt" >"$LIST"
g add -A
: >"$LIST"
NOSTAGE=1 check pass "index: the list as staged, its pin unstaged-deleted"
bytes 100 small.txt
g add -A
g commit -q --no-verify -m small

# --- hook ---------------------------------------------------------------------

head=$(g rev-parse HEAD)
bytes 21000 huge.txt
g add huge.txt
if g commit -q -m huge >"$WORK/out" 2>&1; then
  fail "hook stopped: the commit went through"
elif [ "$(g rev-parse HEAD)" != "$head" ]; then
  fail "hook stopped: HEAD moved"
elif grep -q "huge.txt: 21000 bytes" "$WORK/out" && grep -q "How to split" "$WORK/out"; then
  pass "hook stopped: the commit was stopped, with how to split the file"
else
  fail "hook stopped: no file or advice in: $(cat "$WORK/out")"
fi

echo hello >"$R/hello.txt"
g add hello.txt
start=$SECONDS
if g commit -q -m hello -- hello.txt >"$WORK/out" 2>&1; then
  pass "hook paths: git commit hello.txt landed with huge.txt staged"
  if [ "$(g show --name-only --format= HEAD)" = hello.txt ]; then
    pass "hook lands: the small file alone went in"
  else
    fail "hook lands: HEAD holds $(g show --name-only --format= HEAD)"
  fi
else
  fail "hook paths: stopped: $(cat "$WORK/out")"
fi
if [ $((SECONDS - start)) -lt 3 ]; then
  pass "hook fast: $((SECONDS - start)) s"
else
  fail "hook fast: $((SECONDS - start)) s"
fi
g rm -q --cached huge.txt
rm "$R/huge.txt"

head=$(g rev-parse HEAD)
bytes 22000 small.txt
if g commit -q -a -m grow >"$WORK/out" 2>&1; then
  fail "hook -a: the commit went through"
elif [ "$(g rev-parse HEAD)" = "$head" ] && grep -q "small.txt: 22000 bytes" "$WORK/out"; then
  pass "hook -a: an oversize edit committed with -a was stopped"
else
  fail "hook -a: $(cat "$WORK/out")"
fi

events=$(cat "$H"/.dotfiles/.logs/*_git_pre_commit/events.log 2>/dev/null)
if [ "$(grep -c 'size check passed' <<<"$events")" -eq 1 ] \
  && [ "$(grep -c 'size check FAILED' <<<"$events")" -eq 2 ]; then
  pass "hook log: one pass and two stops noted"
else
  fail "hook log: $events"
fi

finish
