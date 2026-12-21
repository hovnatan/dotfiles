#!/usr/bin/env bash
#
# md_view_test.sh -- the md-view skill (home/.agents/skills/md-view/): md_view.sh
# on markdown files made here, and page.js's sorting rules under node
# (md_view_page_test.js). Needs pandoc and node; about 2 s. What page.js does
# to a page in a browser (the keys, the help) is not checked here.
#
# The script runs from a copy of the skill in a made-up checkout, with a HOME
# and a TMPDIR of its own, so its event log and its pages stay in the work
# dir, and what opens a page there is a `rex` and an open_clean.sh that only
# record their arguments.
#
#   folds       a lone level-1 heading is the title, its lead text outside
#               any fold; a level-2 section is a fold of level 1 and the
#               level-3 one inside it of level 2, each with its id
#   title       the tab is named by the lone title, else by the file
#   several     with two level-1 headings each is a fold of level 1
#   type        straight quotes come out curly, code as typed; a dollar
#               amount stays text, $x^2$ is MathML
#   tables      a closing "total" row is the table's foot, a row named
#               "all-in" is not; a cell over 20 characters is class "wraps",
#               one over 40 "prose", a shorter one neither
#   one file    page.js and an image beside the file are embedded, and the
#               page asks for nothing over the network
#   open        in a Rex terminal `rex open` gets every page, in order;
#               --no-open calls nothing; outside Rex on a Mac it is
#               open_clean.sh, elsewhere exit 1 with nothing rendered
#   refusals    a file that is not there; no file at all
#   page.js     md_view_page_test.js
#
# Exit 0 = all passed; on failure the work dir is kept and printed.
set -uo pipefail

for tool in pandoc node; do
  command -v "$tool" >/dev/null || {
    echo "md_view_test.sh: $tool not on PATH" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
trap drop_work EXIT

SKILL=$WORK/repo/home/.agents/skills/md-view
mkdir -p "$WORK/bin" "$WORK/home" "$WORK/notes" "$WORK/repo/scripts/macos" "$(dirname "$SKILL")"
cp -R "$REPO/home/.agents/skills/md-view" "$SKILL"
ln -s "$REPO/scripts/lib" "$REPO/scripts/prune_logs.sh" "$WORK/repo/scripts/"
printf '#!/bin/sh\necho "rex $*" >> "$CALLS"\n' >"$WORK/bin/rex"
printf '#!/bin/sh\necho "open_clean.sh $*" >> "$CALLS"\n' >"$WORK/repo/scripts/macos/open_clean.sh"
chmod +x "$WORK/bin/rex" "$WORK/repo/scripts/macos/open_clean.sh"
export CALLS="$WORK/calls" HOME="$WORK/home" TMPDIR="$WORK"
PATH="$WORK/bin:$PATH"
unset REX_BLOCK

echo '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>' >"$WORK/notes/dot.svg"
cat >"$WORK/notes/one.md" <<'MD'
# The Report

Lead text with a "quoted" word, `a "code" span`, a cost of $0.21 / $0.63
and the term $x^2$.

## First part

Body of the first part. ![a dot](dot.svg)

### A detail

Deep text.

## Second part

| task | result |
| --- | --- |
| A-1 | a cell long enough to be told from the short ones beside it |
| **Total** | 3/3 |

| task | result |
| --- | --- |
| A-1 | a middling cell of thirty chars |
| all-in | 3/3 |
MD
cat >"$WORK/notes/two.md" <<'MD'
# Alpha

Text of alpha.

# Beta

Text of beta.
MD
one=$WORK/md_view$WORK/notes/one.html
two=$WORK/md_view$WORK/notes/two.html

# run <arguments>: md_view.sh with them, its output and its calls kept for shown.
run() {
  rm -f "$CALLS"
  "$SKILL/md_view.sh" "$@" >"$WORK/printed" 2>"$WORK/err"
  status=$?
  return "$status"
}
calls() { cat "$CALLS" 2>/dev/null; }
shown() { echo "exit $status, printed: $(cat "$WORK/printed"), calls: $(calls), stderr: $(cat "$WORK/err")"; }
# has <file> <what> <fixed string>: the file holds the string.
has() {
  if grep -qF -- "$3" "$1"; then pass "$2"; else fail "$2: no '$3' in $1"; fi
}
# lacks <file> <what> <fixed string>
lacks() {
  if grep -qF -- "$3" "$1"; then fail "$2: '$3' in $1"; else pass "$2"; fi
}

if run --no-open "$WORK/notes/one.md" "$WORK/notes/two.md" && [ -z "$(calls)" ] \
  && grep -qF "page $one" "$WORK/printed" && grep -qF "page $two" "$WORK/printed"; then
  pass "--no-open: both pages written and named, nothing opened"
else
  fail "--no-open: $(shown)"
fi

has "$one" "folds: a level-2 section is a fold of level 1" '<details class="fold" id="first-part" data-level="1" style="--level:1"><summary>'
has "$one" "folds: the level-3 section in it is of level 2" '<details class="fold" id="a-detail" data-level="2" style="--level:2"><summary>'
has "$one" "folds: the lone title keeps its id" '<h1 id="the-report">The Report</h1>'
lacks "$one" "folds: the lone title is no fold" 'id="the-report" data-level'
opened=$(grep -c '<details' "$one")
closed=$(grep -c '</details>' "$one")
bodies=$(grep -c '<div class="fold-body">' "$one")
if [ "$opened $closed $bodies" = "3 3 3" ]; then
  pass "folds: three, each closed, each with its body"
else
  fail "folds: $opened opened, $closed closed, $bodies bodies, 3 of each wanted"
fi
lead=$(grep -n 'Lead text' "$one" | cut -d: -f1)
first=$(grep -n '<details' "$one" | head -1 | cut -d: -f1)
if [ -n "$lead" ] && [ "$lead" -lt "$first" ]; then
  pass "folds: the lead text is before the first fold"
else
  fail "folds: lead text at line '$lead', first fold at line $first"
fi

has "$one" "title: the lone title names the tab" '<title>The Report</title>'
has "$two" "title: with two titles the file names it" '<title>two.md</title>'
has "$two" "several: the first level-1 heading is a fold" '<details class="fold" id="alpha" data-level="1"'
has "$two" "several: and the second" '<details class="fold" id="beta" data-level="1"'

has "$one" "type: quotes are curly" '“quoted”'
has "$one" "type: code is as typed" '<code>a &quot;code&quot; span</code>'
has "$one" "type: a dollar amount stays text" '$0.21 / $0.63'
has "$one" "type: a formula is MathML" '<math'

if [ "$(grep -c '<tfoot>' "$one")" = 1 ] && [ "$(grep -A3 '<tfoot>' "$one" | grep -c 'Total')" = 1 ]; then
  pass "tables: the total row is its table's foot, the row named all-in is not one"
else
  fail "tables: $(grep -c '<tfoot>' "$one") foot(s): $(grep -A3 '<tfoot>' "$one" | tr -d '\n')"
fi
if [ "$(grep -c '<t[dh] class=' "$one")" = 2 ]; then
  has "$one" "tables: the longest cell is prose" '<td class="prose">a cell long enough'
  has "$one" "tables: the middling one wraps, the short ones are neither" '<td class="wraps">a middling cell'
else
  fail "tables: $(grep -c '<t[dh] class=' "$one") cells with a class, 2 wanted"
fi

has "$one" "one file: page.js is in the page" 'function cellValue'
lacks "$one" "one file: no script is left as a link" '<script src'
has "$one" "one file: the image is embedded" 'src="data:image/svg+xml'
lacks "$one" "one file: no stylesheet is fetched" '<link'
lacks "$one" "one file: nothing has a src on the network" 'src="http'

if REX_BLOCK=block:test run "$WORK/notes/one.md" "$WORK/notes/two.md" && [ "$(calls)" = "rex open $one $two" ]; then
  pass "open: in a Rex terminal, rex open gets both pages in order"
else
  fail "open: in Rex: $(shown)"
fi

rm -f "$one"
if [ "$(uname)" = Darwin ]; then
  if run "$WORK/notes/one.md" && [ "$(calls)" = "open_clean.sh $one" ]; then
    pass "open: outside Rex on a Mac, open_clean.sh gets the page"
  else
    fail "open: outside Rex: $(shown)"
  fi
else
  run "$WORK/notes/one.md"
  if [ $? -eq 1 ] && grep -q -- '--no-open' "$WORK/err" && [ ! -e "$one" ] && [ -z "$(calls)" ]; then
    pass "open: outside Rex on Linux it stops, naming --no-open, with nothing rendered"
  else
    fail "open: outside Rex: page $([ -e "$one" ] && echo written || echo absent), $(shown)"
  fi
fi

rm -f "$one"
run --no-open "$WORK/notes/one.md" "$WORK/notes/gone.md"
if [ $? -eq 1 ] && grep -q 'no such file: .*gone.md' "$WORK/err" && [ ! -e "$one" ]; then
  pass "refusals: a missing file is named, nothing rendered"
else
  fail "refusals: missing file: $(shown)"
fi
run --no-open
if [ $? -eq 1 ] && grep -q 'usage:' "$WORK/err"; then
  pass "refusals: no file gives the usage"
else
  fail "refusals: no file: $(shown)"
fi

if node "$REPO/scripts/tests/md_view_page_test.js" "$REPO" "$WORK/page_test.log" >"$WORK/page_test.out" 2>&1; then
  pass "page.js: $(grep -c ' PASS$' "$WORK/page_test.out") scenarios"
else
  fail "page.js: $(grep -v ' PASS$' "$WORK/page_test.out")"
fi

finish
