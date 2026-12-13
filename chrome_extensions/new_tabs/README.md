# New Tabs Chrome extension

Manifest V3 extension that:

- In a tab that is in a tab group, opens plain left-clicked HTTP(S) links in new
  foreground tabs (`open_links_in_new_tab.js`, skipping same-document `#` anchors,
  `download` links, non-GET `data-method` links, `contenteditable` editors, nested
  buttons/inputs, and modified clicks). A tab outside any group is left to the page.
- Moves a tab opened from another tab (a link, a duplicate) out of that tab's group and
  to the rightmost edge of the tab bar (`rightmost_tabs.mjs`). It leaves alone pinned
  tabs, tabs Chrome creates without an opener (a reopened tab), a tab Chrome groups
  after creating it (a saved group opened from the bookmarks bar, whose tabs get the tab
  in front as their opener), and the tabs a window gets in its first two seconds (a
  restored window).

Each tab it moves, takes out of a group, or leaves in a group Chrome gave it afterwards
is a line in Hammerspoon's `chrome_tabs` log (`action_log.mjs`), beside the hud
extension's record of each window's groups:

```bash
grep new_tabs: ~/.dotfiles/.logs/*_chrome_tabs/events.log | tail
```

Its one permission is `http://127.0.0.1/*`, to send those lines. Where no Hammerspoon
is listening the line is a warning in the service worker's console instead.

## Install (once per Chrome profile)

1. Open `chrome://extensions` in the Chrome profile (repeat in both `work` and
   `personal`).
2. Turn on **Developer mode** (top right).
3. Click **Load unpacked** and pick `~/.dotfiles/chrome_extensions/new_tabs`.

Updates pulled into `~/.dotfiles` apply after clicking the extension's reload icon in
`chrome://extensions`; a tab that is already open picks up the link handling on refresh.

## Verify

In a tab that sits in a tab group, click a link: it opens in a new tab at the far right
of the tab bar, outside the group, and the tab you clicked in stays where it was. The
same link clicked in a tab outside any group opens in that tab. A saved group clicked in
the bookmarks bar opens whole, in a window of any age. A move that fails is in the
`chrome_tabs` log and in the service worker's console (`chrome://extensions`, **Inspect
views** under New Tabs).
