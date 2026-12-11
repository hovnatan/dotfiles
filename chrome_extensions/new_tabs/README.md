# New Tabs Chrome extension

Manifest V3 extension that:

- In a tab that is in a tab group, opens plain left-clicked HTTP(S) links in new
  foreground tabs (`open_links_in_new_tab.js`, skipping same-document `#` anchors,
  `download` links, non-GET `data-method` links, `contenteditable` editors, nested
  buttons/inputs, and modified clicks). A tab outside any group is left to the page.
- Moves a tab opened from another tab (a link, a duplicate) out of any tab group and to
  the rightmost edge of the tab bar (`rightmost_tabs.mjs`). It leaves alone pinned tabs,
  tabs Chrome creates without an opener (a reopened tab), and the tabs a window gets in
  its first two seconds (a restored window).

It asks for no permissions.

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
same link clicked in a tab outside any group opens in that tab. A move that fails is
logged in the service worker's console (`chrome://extensions`, **Inspect views** under
New Tabs).
