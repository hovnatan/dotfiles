---
name: md-view
description: "Markdown shown to me as a folded HTML page in my browser. Load when I ask to view, read or see a markdown file, or to render one."
---

# md-view: a markdown file as a folded page in my browser

Run `md_view.sh <file.md>...`, beside this file. It renders each file with
pandoc into one HTML page under `${TMPDIR:-/tmp}/md_view/`, says where the
page is, and opens it where I sit: with `rex open` in a Rex terminal, which
reaches my computer from a remote box, on a Mac outside Rex as the Dock would.

The page opens folded at its headings, as nvim would show it: a lone top
heading stays as the title with the text under it, every other section is
closed until I open it. A click on a table's column heading sorts by it.
`?` on the page lists the keys.

- **Anywhere else no browser is in reach**, and the script stops before
  rendering. Render with `--no-open` and hand me the page (file-share skill).
- **`rex open` needs Remote Control turned on in the Rex app.** Show me its
  refusal as it is; the setting is mine to change.
- **Only the page travels.** Its images are embedded; a link to another local
  file leads nowhere. Tell me when the file leans on such links, and render
  the files they name in the same call when I am likely to follow them.
- **Render the file as it is on disk**, and tell me when that differs from
  the pushed copy I may have open elsewhere.
- **You cannot see my screen.** Report the page as sent. To see it yourself,
  `playwright screenshot file://<page> <png>`; on Linux that draws fallback
  fonts, so judge the layout by it and leave the type to me.

The type is `page.html`, whose header says which rules it follows; the keys
and the sorting are `page.js`; what is a fold, a table's foot or a cell that
may wrap is `fold.lua`. After changing any of them or the script, run
`~/.dotfiles/scripts/tests/md_view_test.sh`.
