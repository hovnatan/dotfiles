# Notes: migrating from Hammerspoon 1 to Hammerspoon 2

Written 2026-11-30 on the Mac (macOS 27.2.1, Hammerspoon 1.1.1, Hammerspoon 2
`1.0.0-beta.5` build 1405). **Paused until Hammerspoon 2 reaches an official 1.0
release**: all automation stays on Hammerspoon 1 for now. This records the compatibility
audit, module-by-module migration map, and open API checks for when work resumes.

## Executive summary

- **Zero drop-in compatibility:** Hammerspoon 2 is a Swift + JavaScriptCore rewrite
  (`~/.config/Hammerspoon2/init.js`, `hs2` CLI, macOS 27+). It cannot load `init.lua`
  and has no config converter; every `.lua` module and unit test must be rewritten in
  JavaScript.
- **Coexists cleanly with v1:** `Hammerspoon 2.app` (`net.tenshu.Hammerspoon-2`) uses
  its own config path, so modules can be migrated one by one while v1 runs the rest.
- **Codebase is well-shaped for a port:** pure-logic cores (`eye_breaks_core.lua`,
  `ghostty_rshot_core.lua`, `display_wake.lua` holder filter), shared wrappers
  (`app_watcher.lua`, `menubar_pill.lua`, `event_log.lua`, `failure.lua`, `chrome.lua`,
  `local_config.lua`), and external scripts (`scripts/appearance.sh`,
  `scripts/macos/night_shift.swift`, `scripts/prune_logs.sh`) isolate most `hs.*`
  coupling. The repo already has JS/TS lint via `biome` (`scripts/check.sh typescript`).

## Key platform changes in Hammerspoon 2

- **Language & stdlib:** JavaScript (CommonJS `require` / `module.exports`). Native
  `JSON`, `Math`, Unicode strings, `console.log`, and array methods replace `hs.json`,
  `hs.math`, `hs.utf8`, `hs.inspect`, and `hs.fnutils`.
- **UI overhaul (`hs.ui`):** `hs.webview`, `hs.drawing`, `hs.alert`, `hs.dialog`, and
  `hs.styledtext` are deprecated in favor of a SwiftUI-backed `hs.ui` module;
  `hs.canvas` remains as the imperative drawing surface.
  - Biggest win: `panel.lua`, under `picker`, `middle_menu` and `shortcuts` (WebKit, ~30 MB
    per process, plus the transparent two-rAF reveal workaround), can
    become a native SwiftUI panel.
- **Accessibility (`hs.ax`):** `hs.axuielement` and `hs.axuielement.observer` are
  unified under `hs.ax`. Watchers attach to arbitrary elements via
  `hs.ax.on(element, notification, listener)` (with `.off()` / `.once()` and automatic
  cleanup when the element is destroyed). `hs.ax.elementAtPosition`,
  `element.actionNames()`, and `element.performAction()` are present.
- **CLI (`hs2`):** reads JavaScript from stdin (`hs2 --no-prompt`), requires
  `hs.ipc.start()` in `init.js`, and eliminates the need for `print_guard.lua`.
- **Official references:**
  - Repo: `https://github.com/Hammerspoon/Hammerspoon2`
  - Migration guide: `https://www.hammerspoon.org/2/main/js/migration-guide.html`
  - In-app docs: `hs.docs.show()`

## Module-by-module map

| Module | Disposition | Notes |
| --- | --- | --- |
| `print_guard.lua` | Drop | v1 `hs.ipc` print-hook workaround; obsolete in v2 |
| `scripts/appearance.sh`, `scripts/macos/night_shift.swift`, `scripts/prune_logs.sh` | Keep as-is | External scripts; unchanged |
| `eye_breaks_core.lua`, `ghostty_rshot_core.lua` | Mechanical port | Pure logic; port directly to JS + `node --test` (or `bun test`) |
| `event_log.lua`, `failure.lua`, `local_config.lua`, `app_watcher.lua`, `chrome.lua`, `pushover.lua` | Small port | Shared glue; `failure.lua` moves alerts to `hs.ui` |
| `appearance.lua`, `appearance_hosts.lua`, `mpv_night_shift.lua` | Easy port | `hs.distributednotifications`, `hs.caffeinate`, `hs.task` |
| `display_wake.lua` | Port + verify | Holder filter ports directly; needs v2's `hs.caffeinate.currentAssertions` (check 6) |
| `url_dispatcher.lua` | Port + verify | Verify `hs.urlevent` default HTTP handler and set `Hammerspoon 2.app` as default browser when cutting over |
| `mic_mute.lua` | Port + verify | Verify `hs.audiodevice` per-device mute/volume watchers and hotplug callbacks; port pill to `hs.ui` or `hs.canvas` |
| `ghostty_rshot.lua` | Port + verify | Verify `hs.eventtap`, `hs.osascript`, and `hs.pasteboard` UTI filtering; reuses new `picker` |
| `panel.lua`, `picker`, `shortcuts` (+ `.html`) | Redesign on `hs.ui` | Replace the WKWebView panel with a SwiftUI one; verify fullscreen Space overlay without Space switching |
| `eye_breaks.lua`, `menubar_pill.lua` | Redesign UI | Keep `eye_breaks_core`; port badge, break overlay, and menu-bar pills to `hs.ui` / `hs.canvas`; verify `hs.caffeinate.sessionProperties` |
| `dock_cycle.lua` | Verify `hs.ax` first | Depends on `hs.ax.on(dockList, selectedChildrenChanged, ...)` and `hs.eventtap` on left click |
| `force_us_layout.lua` | Verify `hs.ax` first | Depends on `hs.ax.on` for a focused-window change in `com.apple.campo` (the Spotlight panel) and `hs.keycodes` |
| `clear_notifications.lua` | Verify `hs.ax` first | Depends on `element.actionNames()`, `element.performAction()`, and AX timeout |
| `middle_menu.lua` + `.html` | Verify `hs.ax` first | `hs.ax.elementAtPosition()` with bounded timeout inside middle-click tap; panel as `panel.lua` |
| `cmd_switcher.lua` | Port + verify | Verify an `hs.eventtap` on `keyDown` swallows `⌘⇥` ahead of macOS's own switcher and sees `flagsChanged` for the `⌘` release; shows the HUD through `middle_menu` |
| `windowd.lua` | Redesign transport | v2 documents no client for a named message port (check 7) |

## Open API checks when 1.0 ships

Before migrating the harder modules, enable `hs.ipc.start()` in
`~/.config/Hammerspoon2/init.js`, grant Accessibility to `Hammerspoon 2.app`, and
verify each of these live via `hs2 --no-prompt` or `hs.docs.show()`:

1. **`hs.ax` timeouts & Dock observer:** does `hs.ax` expose per-element messaging
   timeouts (`AXUIElementSetMessagingTimeout`, needed by `middle_menu` and
   `clear_notifications`), and does `hs.ax.on` fire `selectedChildrenChanged` on
   the Dock's `AXList` element, and a focused-window change on the application
   element of `com.apple.campo` (`force_us_layout`)?
2. **`hs.ui` over fullscreen Spaces:** can an `hs.ui` floating panel appear over a
   fullscreen Ghostty Space (`fullScreenAuxiliary` / `moveToActiveSpace`), take
   keyboard focus, and return focus cleanly on pick/Esc without switching Spaces?
3. **`hs.audiodevice`:** are per-device input mute/volume setters and device watchers
   (`mute`, `vmvc`, `dev#`, `dIn `) exposed with parity for `mic_mute`?
4. **`hs.urlevent`:** does v2 support acting as the macOS default `http`/`https`
   handler (`setDefaultHandler` + `httpCallback` equivalent)?
5. **System hooks:** verify `hs.caffeinate.sessionProperties` (lock state at reload),
   `hs.keycodes.currentSourceID`, `hs.distributednotifications`, `hs.osascript`, and
   `hs.pasteboard` UTI inspection.
6. **Power assertions:** check whether v2 has `hs.caffeinate.currentAssertions`;
   without it a port would have to read `pmset -g assertions`, whose USB device names
   can hold bytes that are not UTF-8 (v1 needed `iconv -c` for them).
7. **A way to ask windowd:** `windowd.lua` sends on the daemon's message port with
   v1's `hs.ipc.remotePort`. v2's documented `hs.ipc` is only the bridge for `hs2`
   (`start`, `stop`, `installBinary`), with no client for another process's port
   (docs read 2026-12-02; the source was not). Is there one undocumented? If not,
   either windowd gains a Unix socket for `hs.socket`, whose API is callbacks, where
   today's call hands the list back to its caller (v1 runs the run loop under it
   meanwhile), or `hs.task` runs `windowd list --json` and `windowd focus <id>`.

## Suggested migration order

1. **Wave 1 (foundation + low-risk):** `event_log`, `failure`, `local_config`,
   `app_watcher`, `chrome`, `pushover`, `appearance`, `mpv_night_shift`.
   Comment each out in `home/.hammerspoon/init.lua` as it moves.
2. **Wave 2 (`hs.ui` modules):** `panel` + `picker` + `shortcuts` (SwiftUI),
   `menubar_pill`, `eye_breaks` + `eye_breaks_core` + `display_wake`, `mic_mute`,
   `ghostty_rshot`.
3. **Wave 3 (`hs.ax` + default browser):** `clear_notifications`, `middle_menu`,
   `windowd`, `cmd_switcher`, `dock_cycle`, `force_us_layout`,
   `url_dispatcher`.
4. **Wave 4 (cutover):** retire `home/.hammerspoon/`, switch `Brewfile` from
   `hammerspoon` to `hammerspoon2`, wire `~/.config/Hammerspoon2` in
   `scripts/setup_user_symlinks.sh`, and update `scripts/update.sh` (`hs2`).

## Reinstalling when ready

Install side-by-side without disturbing Hammerspoon 1:

```bash
brew tap hammerspoon/tap
brew install --cask hammerspoon/tap/hammerspoon2
scripts/macos/open_clean.sh -a "Hammerspoon 2"
```

Checked on `1.0.0-beta.5` (build 1405) on 2026-11-30, then uninstalled and untapped
until 1.0 ships.
