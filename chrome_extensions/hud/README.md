# HUD Windows Chrome extension

Manifest V3 extension that opens window sets, and reports each Chrome window's tab in
front, and whether any of its tabs is playing audio, to Hammerspoon
(`home/.hammerspoon/chrome_tabs.lua`) over loopback HTTP, so the HUD marks a window that
sounds in a tab behind and knows one Chrome gives no title for.

A window's title in the HUD is not from here: it is the name given in Chrome with
**Window > Name Window...**, else the title of the tab in front. Hammerspoon reads the
names over AppleScript (`home/.hammerspoon/chrome_names.lua`), for which macOS asks once
to let it control Chrome.

## Window sets

A window set is the tabs a named window opens with, kept as bookmarks: the folder
`Windows / gsuite` on the bookmarks bar is the set `gsuite`. Edit it as any bookmarks.
The toolbar button or Option+Shift+W opens the popup:

- Pick a set (arrows and Enter, or type to narrow them): the folder's pages, in no tab
  group, take the place of this window's tabs, and the window takes the name.
- Pick it with Cmd held (Cmd+Enter or Cmd+click): the window of that name comes forward,
  or a new one opens with the pages.
- Under **Save this window as**, type a name and press Enter: the window's tabs become
  that set, in place of what it had, and the window takes the name. A window that has a
  name has it filled in, to update its own set.

The toolbar button has the first four letters of its window's name as a badge, and the
name in its tooltip. A name given with **Window > Name Window...** shows there once a
window opens or the popup does: Chrome does not tell an extension of it.

A set changes only when saved or edited, never as you browse. It holds pages alone, not
which tabs were pinned. To make one of a saved tab group, open the group in a window of
its own and save that window; the group stays as it is.

Hammerspoon has to be running, since only it can read and set window names. An error
shows in the popup, or, where that has closed, as a `!` on the toolbar button until the
popup is opened again. The key is changed at `chrome://extensions/shortcuts`.

## Install (once per Chrome profile)

1. Open `chrome://extensions` in the Chrome profile (repeat in both `work` and
   `personal`).
2. Turn on **Developer mode** (top right).
3. Click **Load unpacked** and pick `~/.dotfiles/chrome_extensions/hud`.
4. Optional: click **Details** and enable **Allow in Incognito** if you want incognito
   windows covered too.

Updates pulled into `~/.dotfiles` apply after clicking the extension's reload icon in
`chrome://extensions`. Until then Hammerspoon turns away an extension of an older
snapshot version, logging `unsupported snapshot version`, and sound in a tab behind goes
unmarked in that profile.

## Verify

Reload Hammerspoon (`hs -q -c 'hs.reload()'`), then check the latest
`chrome_tabs` log under `~/.dotfiles/.logs/`:

```bash
tail -n 20 ~/.dotfiles/.logs/*_chrome_tabs/events.log
```

Or inspect the live state in Hammerspoon:

```bash
hs -q -c 'return hs.inspect(require("chrome_tabs").status())'
```
