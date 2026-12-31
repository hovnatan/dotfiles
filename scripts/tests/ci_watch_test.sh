#!/usr/bin/env bash
# ci_watch_test.sh -- scripts/ci_watch.sh against a stand-in for gh, which
# answers from files, and a sleep that takes no time: each way it can end, and
# the exit status it ends with.
set -uo pipefail

command -v jq >/dev/null || {
  echo "ci_watch_test.sh: jq not on PATH (nix/packages.nix)" >&2
  exit 1
}
# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
trap drop_work EXIT
mkdir -p "$WORK/bin" "$WORK/home/.dotfiles/.logs"
date -u +%Y%m%d >"$WORK/home/.dotfiles/.logs/.pruned"

cat >"$WORK/bin/gh" <<STUB
#!/usr/bin/env bash
path=\${*: -1}
case \$path in
  */runs\?*)
    n=\$(cat "$WORK/gh/n" 2>/dev/null || echo 0)
    n=\$((n + 1))
    echo "\$n" >"$WORK/gh/n"
    [ -e "$WORK/gh/runs.\$n" ] || n=last
    cat "$WORK/gh/runs.\$n"
    ;;
  */runs/*/jobs\?*) id=\${path#*/runs/}; cat "$WORK/gh/jobs.\${id%%/*}" ;;
  */jobs/*/logs) id=\${path#*/jobs/}; cat "$WORK/gh/log.\${id%%/*}" ;;
  *) echo "gh stub: \$*" >&2; exit 1 ;;
esac
STUB
printf '#!/bin/sh\n' >"$WORK/bin/sleep"
chmod +x "$WORK/bin/gh" "$WORK/bin/sleep"

fresh() { rm -rf "$WORK/gh" && mkdir "$WORK/gh"; }
runs() { # <n | last> <id>:<name>:<status>:<conclusion>:<age in seconds>...
  local file=$1
  shift
  printf '%s\n' "$@" | jq -Rn '{workflow_runs: [inputs | split(":")
    | {id: (.[0] | tonumber), name: .[1], status: .[2], conclusion: .[3],
       updated_at: (now - (.[4] | tonumber) | floor | todateiso8601)}]}' >"$WORK/gh/runs.$file"
}
jobs() { # <run id> <id>:<name>:<status>:<conclusion>:<runner id>...
  local run=$1
  shift
  printf '%s\n' "$@" | jq -Rn '{jobs: [inputs | split(":")
    | {id: (.[0] | tonumber), name: .[1], status: .[2], conclusion: .[3], runner_id: (.[4] | tonumber),
       steps: (if .[4] == "0" then [] else [{}] end)}]}' >"$WORK/gh/jobs.$run"
}
ends() { # <what> <exit status> <text its output holds>
  local out status
  out=$(HOME="$WORK/home" PATH="$WORK/bin:$PATH" "$REPO/scripts/ci_watch.sh" 2>&1)
  status=$?
  if [ "$status" -eq "$2" ] && [[ $out == *"$3"* ]]; then pass "$1"; else
    fail "$1: exit $status, expected $2 with '$3': $out"
  fi
}

fresh
runs 1 1:lua:completed:success:9 2:tests:in_progress::9
runs last 1:lua:completed:success:9 2:tests:completed:success:9
jobs 2 21:e2e:in_progress::7
ends "all pass, once the last is done" 0 "ENDED: passed"

fresh
runs last 2:tests:in_progress::9
jobs 2 21:ubuntu:completed:failure:7 22:macos:queued::0
printf '2026-12-31T02:11:51.6Z \033[31m02:11:51 FAIL  test:theme\033[0m\n2026-12-31T02:11:52.1Z PASS other\n' >"$WORK/gh/log.21"
ends "a failed job ends it while another waits for a machine" 1 "FAILED tests: ubuntu"
ends "and its failing lines are shown, without times and colours" 1 $'\n  02:11:51 FAIL  test:theme\n'

fresh
runs last 2:tests:completed:failure:9
jobs 2 21:ubuntu:completed:cancelled:7
echo x >"$WORK/gh/log.21"
ends "a job cancelled while it ran is a failure" 1 "ENDED: failed"

fresh
runs 1 2:tests:completed:failure:20
runs last 2:tests:completed:success:9
jobs 2 21:ubuntu:completed:success:7 22:macos:completed:cancelled:0
ends "a job with no machine is waited for: its rerun passes" 0 "a rerun is due"

fresh
runs last 2:tests:completed:failure:900
jobs 2 21:ubuntu:completed:success:7 22:macos:completed:cancelled:0
ends "no rerun came: no machine, which is not a failure" 4 "ENDED: no machine: tests: macos"

fresh
runs last 2:tests:completed:startup_failure:9
ends "a workflow that does not start is a failure" 1 "the workflow did not start"

fresh
runs last 2:tests:in_progress::9
jobs 2 21:ubuntu:in_progress::7
ends "a run that never ends: the time limit" 3 "ENDED: time limit: tests"

fresh
echo '{"workflow_runs": []}' >"$WORK/gh/runs.last"
ends "a commit with no runs" 2 "is it pushed?"

fresh
ends "GitHub out of reach" 2 "ENDED: error: GitHub did not list the runs"

finish
