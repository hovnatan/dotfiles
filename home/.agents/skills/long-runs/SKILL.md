---
name: long-runs
description: "Experiments, sweeps, benchmarks, migrations and other long jobs: progress I can watch, results saved as they are produced, and a README left beside the artifacts. Load before writing or launching one, and before writing up its results."
---

# Long runs

## Observability: report progress as it happens, not only at the end

Write code and experiments so I can watch them work, at whatever cadence
suits the loop - per step when steps are slow, every N steps or few seconds
when they are fast - stamping each line with a time and an index or key so it
means something on its own. Output piped or redirected to a file is
block-buffered, so flush at the emit site (`print(..., flush=True)`,
line-buffered result files) and the lines land as they are written.

Persist as you go, not only to the terminal. Append results as they are
produced, and write anything expensive to recompute to a temp file in the
same directory and rename it into place, so a kill mid-write cannot corrupt
it. A run killed at 80% should leave 80% of its output on disk and be
inspectable mid-flight. Unless the project has its own layout, put it under
`.logs/<timestamp>_<work_description>/` (UTC `YYYYMMDD_HHMMSS`) in the most
specific folder the work belongs to - the experiment's own
package/environment folder, not the repo root; fall back to the repo root
`.logs/` only when no subfolder clearly owns the work. `.logs` is gitignored
on this machine only - add it to the project's .gitignore anywhere else. Tell
me the path when the run starts.

Keep it proportionate: where reporting genuinely costs real performance,
lengthen the interval rather than dropping it, and say when you make that
trade. The same goes for your own long tasks - surface a finding when you
have it instead of holding everything for the final report, unless the task's
output contract is a single structured payload.

## Results: leave a handoff document next to the artifacts

When a task produces results someone will later read, compare against, or
reproduce - an experiment, a sweep, a benchmark, a migration - write or extend
a README next to the artifacts as part of finishing the task, not only when I
ask. Put it in the most specific folder that owns the work, and extend the
existing document when the work continues an earlier experiment rather than
starting a rival one; splitting one experiment's record across two places is
worse than a long file.

What earns its place: the headline numbers in a table (per-run and aggregate,
with the spread, not just the winner); what was held fixed and what varied
(seeds, splits, thresholds, hardware); the takeaway a reader should quote,
and the one they should not; where the artifacts live (DVC path, bucket, run
dirs) and the revision that produced them; the exact commands to reproduce;
and the gotchas that cost me time - stale config fields, CLI flags whose
defaults surprised us, wall-clock per stage. Prefer plain numbers over
adjectives, and say which result is noise.
