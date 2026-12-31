#!/usr/bin/env bash
#
# ci_watch.sh -- wait for CI on a pushed commit and say how it ended. Run it
# in the background after a push:
#
#   scripts/ci_watch.sh [<commit>]     default: HEAD
#
# It ends at the first job that fails, without waiting for the others, and
# prints that job's failing lines and where its whole log is. The last line and
# the exit status are the result:
#
#   0  ENDED: passed
#   1  ENDED: failed
#   2  ENDED: error        GitHub not reached, or no CI run for the commit
#   3  ENDED: time limit
#   4  ENDED: no machine   all that ran passed, but a job never got a machine,
#                          its reruns (rerun_unassigned.yml) included
#
# Needs gh, logged in, and jq.

set -euo pipefail

POLL_SECONDS=30
LIMIT_POLLS=180 # 90 minutes: a job waits 15 for a machine, up to 4 times
APPEAR_POLLS=4  # for GitHub to make the runs of a push
RERUN_GRACE_SECONDS=300
HEARTBEAT_POLLS=10

if [ $# -gt 1 ] || [[ ${1:-} == -* ]]; then
  echo "usage: ci_watch.sh [<commit>]" >&2
  exit 2
fi
cd "$(dirname "$0")/.."
# shellcheck source=scripts/lib/event_log.sh
. scripts/lib/event_log.sh

for tool in gh jq; do
  command -v "$tool" >/dev/null || {
    echo "ci_watch.sh: $tool not on PATH (nix/packages.nix)" >&2
    exit 2
  }
done
commit=$(git rev-parse --verify --quiet "${1:-HEAD}^{commit}") || {
  echo "ci_watch.sh: no commit '${1:-HEAD}' in this clone" >&2
  exit 2
}
event_log_start ci_watch

end() {
  log "ENDED: $2"
  exit "$1"
}

github() {
  local path=$1 try
  shift
  for try in 1 2 3; do
    [ "$try" -eq 1 ] || sleep "$POLL_SECONDS"
    gh api "$@" "repos/{owner}/{repo}/actions/$path" && return
  done
  return 1
}

RUNS_TO_TSV='.workflow_runs[] | [.id, .name,
  (if .status != "completed" then "unfinished"
   elif .conclusion | IN("success", "skipped", "neutral") then "passed"
   elif .conclusion == "startup_failure" then "failed"
   else "ended" end),
  (now - (.updated_at | fromdateiso8601) | floor)] | @tsv'
JOBS_TO_TSV='.jobs[] | [.id, .name,
  (if .status != "completed" then "unfinished"
   elif .conclusion | IN("success", "skipped", "neutral") then "passed"
   elif .conclusion == "cancelled" and .runner_id == 0 and .steps == [] then "unassigned"
   else "failed" end)] | @tsv'

show_failure() {
  local job_id=$1 name=$2 file
  file="${EVENT_LOG_FILE%/*}/job_$job_id.log"
  log "FAILED $name"
  if ! github "jobs/$job_id/logs" --allow-escape-sequences >"$file"; then
    log "  its log could not be fetched: gh run view --job $job_id --log"
    return
  fi
  sed -E $'s/\033\\[[0-9;]*[A-Za-z]//g; s/^[0-9T:.-]+Z //' "$file" \
    | awk '/FAIL|##\[error\]/ && ++n <= 20 { print "  " substr($0, 1, 300) }'
  log "  whole log: $file"
}

seen=
for ((poll = 0; poll < LIMIT_POLLS; poll++)); do
  [ "$poll" -eq 0 ] || sleep "$POLL_SECONDS"
  runs=$(github "runs?head_sha=$commit&event=push&per_page=100" | jq -r "$RUNS_TO_TSV") \
    || end 2 "error: GitHub did not list the runs of ${commit:0:12} (message above)"
  if [ -z "$runs" ]; then
    [ "$poll" -lt "$APPEAR_POLLS" ] || end 2 "error: no CI run for ${commit:0:12}: is it pushed?"
    continue
  fi

  passed=0 waiting=() unassigned=() failed=()
  while IFS=$'\t' read -r run_id workflow state age; do
    case $state in
      passed) passed=$((passed + 1)) && continue ;;
      failed) failed+=("-"$'\t'"$workflow: the workflow did not start") && continue ;;
    esac
    jobs=$(github "runs/$run_id/jobs?per_page=100" | jq -r "$JOBS_TO_TSV") \
      || end 2 "error: GitHub did not list the jobs of $workflow (message above)"
    [ "$state" = ended ] || waiting+=("$workflow")
    while IFS=$'\t' read -r job_id job job_state; do
      case $job_state in
        failed) failed+=("$job_id"$'\t'"$workflow: $job") ;;
        unassigned)
          if [ "$state" = ended ] && [ "$age" -gt "$RERUN_GRACE_SECONDS" ]; then
            unassigned+=("$workflow: $job")
          elif [ "$state" = ended ]; then
            waiting+=("$workflow (no machine, a rerun is due)")
          fi
          ;;
      esac
    done <<<"$jobs"
  done <<<"$runs"

  now="$passed passed; waiting for: $(printf '%s, ' "${waiting[@]:-nothing}" | sed 's/, $//')"
  if [ "$now" != "$seen" ] || [ $((poll % HEARTBEAT_POLLS)) -eq 0 ]; then log "$now"; fi
  seen=$now

  if [ "${#failed[@]}" -gt 0 ]; then
    for one in "${failed[@]}"; do
      if [ "${one%%$'\t'*}" = - ]; then log "FAILED ${one#*$'\t'}"; else show_failure "${one%%$'\t'*}" "${one#*$'\t'}"; fi
    done
    end 1 "failed"
  fi
  if [ "${#waiting[@]}" -eq 0 ]; then
    [ "${#unassigned[@]}" -eq 0 ] || end 4 "no machine: $(printf '%s, ' "${unassigned[@]}" | sed 's/, $//')"
    end 0 "passed"
  fi
done
end 3 "time limit: ${waiting[*]:-no run} still unfinished after $((LIMIT_POLLS * POLL_SECONDS / 60)) minutes"
