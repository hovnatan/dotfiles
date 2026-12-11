# HUD Tab Groups Chrome extension

Manifest V3 extension that reports each Chrome window's first named tab group (in tab
strip order) to Hammerspoon (`home/.hammerspoon/chrome_tabs.lua`) over loopback HTTP so
the HUD labels a Chrome window by its first tab group even when another tab is active.

## Install (once per Chrome profile)

1. Open `chrome://extensions` in the Chrome profile (repeat in both `work` and
   `personal`).
2. Turn on **Developer mode** (top right).
3. Click **Load unpacked** and pick `~/.dotfiles/chrome_extensions/hud`.
4. Optional: click **Details** and enable **Allow in Incognito** if you want incognito
   windows covered too.

Updates pulled into `~/.dotfiles` apply after clicking the extension's reload icon in
`chrome://extensions`.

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
