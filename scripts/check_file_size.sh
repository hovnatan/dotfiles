#!/usr/bin/env bash
#
# check_file_size.sh -- no tracked file over 5,000 tokens, counted as
# bytes / 4 (20,000 bytes): past that an agent loses its way in a file.
# scripts/check.sh's `size` check, which the pre-commit hook, the pre-push
# hook and CI run.
#
# It reads the git index, not the working tree, for the files and for the
# list below alike. In the pre-commit hook that is what the commit will hold
# (git points GIT_INDEX_FILE at it for `git commit -a` and
# `git commit <paths>`), and an unstaged edit is not judged.
#
# scripts/file_size_limits.txt holds the exceptions:
#   <bytes> <path>   over the limit when this check came in, pinned: it may
#                    shrink, not grow; its line goes once it is under
#   exempt <path>    binary or vendored, not ours to split
# A line naming no tracked file, or a pinned file now under the limit, fails
# as well, so the list cannot go stale.
#
# Exit 0 = every file within its limit; otherwise each offender is named,
# followed by how to split it.

set -euo pipefail

cd "$(dirname "$0")/.."

LIMIT=20000
LIST=scripts/file_size_limits.txt
limits=$(git cat-file blob ":$LIST" 2>/dev/null) || {
  echo "$LIST is not in the git index: it lists the files exempt from the size limit; git add it"
  exit 1
}

# "<bytes> <path>" for each stage-0 blob in the index (a submodule, mode
# 160000, has no blob here).
sizes=$(
  git ls-files -s -z | tr '\0' '\n' \
    | awk -F'\t' '{ split($1, m, " "); if (m[1] != "160000" && m[3] == "0") print m[2] " " $2 }' \
    | git cat-file --batch-check='%(objectsize) %(rest)'
)

awk -v limit="$LIMIT" -v list="$LIST" '
  function bad(msg) { print "FAIL " msg; failed++ }
  function tokens(b) { return int(b / 4) }

  FILENAME == ARGV[1] {
    if ($0 ~ /^[[:space:]]*(#|$)/) next
    if (NF != 2 || ($1 != "exempt" && $1 !~ /^[0-9]+$/)) {
      bad(list ":" FNR ": not \"<bytes> <path>\" or \"exempt <path>\": " $0)
      next
    }
    if ($2 in cap) { bad(list ":" FNR ": " $2 " is listed twice"); next }
    cap[$2] = $1
    next
  }

  {
    if ($1 !~ /^[0-9]+$/) { bad("git cat-file could not size an index entry: " $0); next }
    size = $1 + 0
    path = substr($0, length($1) + 2)
    files++
    seen[path] = 1
    if (path in cap) {
      if (cap[path] == "exempt") { exempt++; next }
      pinned++
      if (size > cap[path] + 0) {
        bad(path ": " size " bytes (~" tokens(size) " tokens), grown past its pin of " \
          cap[path] " in " list ". Split a part out of it before adding to it; do not raise the pin.")
        split_advice = 1
      } else if (size <= limit) {
        bad(path ": " size " bytes, now under the limit: delete its line from " list ".")
      }
      next
    }
    if (size > limit) {
      bad(path ": " size " bytes (~" tokens(size) " tokens), over the limit of " \
        tokens(limit) " tokens (" limit " bytes; tokens counted as bytes/4).")
      split_advice = 1
    }
  }

  END {
    for (p in cap) if (!(p in seen)) bad(list " names " p ", which is not tracked: delete or rename its line.")
    if (split_advice) {
      print ""
      print "How to split a file that is too big:"
      print "  - Find the separate jobs it does: a feature, a type and the functions on it,"
      print "    the tests for one behaviour. Those are the seams."
      print "  - Move each job to its own file behind a small interface, and leave here only"
      print "    what ties them together. Cutting at an arbitrary line, or adding"
      print "    pass-through wrappers, leaves it harder to follow, not easier."
      print "  - A test file splits by the behaviour under test, shared setup going to a"
      print "    helper that each part loads."
      print "  - Register each new file where the old one is registered (for anything"
      print "    under home/, its part in scripts/setup_user_symlinks.d/)."
    }
    if (failed) exit 1
    print files " files within " limit " bytes (" tokens(limit) " tokens), " \
      pinned + 0 " pinned and " exempt + 0 " exempt in " list
  }
' <(printf '%s\n' "$limits") - <<<"$sizes"
