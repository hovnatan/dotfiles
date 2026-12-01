# Glossary

Shared names for the desktop UI pieces and workflows in this repo. For dotfiles
install, update, and machine-file vocabulary, see [CONTEXT.md](CONTEXT.md).

## Desktop UI

**HUD** (`home/.hammerspoon/middle_menu.lua`, `middle_menu.html`; its keyboard
triggers in `cmd_switcher.lua`):
The two-pane Hammerspoon overlay for switching windows, apps, and toggling quick
system actions.

- **Triggers**: plain middle-click anywhere opens it with the pre-selected row
  under the pointer (so middle-click followed by left-click flips to the previous
  window without moving the mouse); single `Left ⌘` tap toggles it centered on
  the focused screen immediately on release (leaving `Right ⌘` free for
  Superwhisper); `⌘⇥` / `⇧⌘⇥` (All windows) and `` ⌘` `` / `` ⇧⌘` `` (App
  windows) hold-to-switch via AltTab's CLI and focus on `⌘` release (the HUD
  shows after 0.1 s of holding; a flick shorter than that switches directly
  without it). Zathura's viewers, each a process of its own, count as one
  app's windows.
  `Option+middle-click` strips Option and sends a native middle-click to the
  app.
- **Left rail**: stacked tiles for Eye breaks, Mic mute, App windows, All
  windows, Apps, Clear notifications, and Shortcuts. Hovering a pane tile swaps
  the right pane; hovering an action-only tile (Mic mute, Clear notifications)
  hides the right pane; clicking an action tile runs it and closes the HUD.
- **Right pane**: defaults to the active app's MRU windows (from AltTab), with
  row 2 pre-selected; falls back to All windows when the app has fewer than two
  windows. Chrome rows strip the ` - Google Chrome - <Profile>` suffix and show
  a colored profile tag on the left. Zathura rows show the document's file
  name, not the whole path Zathura titles its window with.
- **In-HUD keys**: `e` (start eye break now), `b` (Eye breaks pane), `m` (toggle
  Mic mute), `w` (App windows), `a` (All windows), `p` (Pinned apps), `c` (Clear
  notifications), `/` or `?` (Shortcuts); `1`–`9` picks a row directly;
  `↑`/`↓`/`j`/`k`/`Ctrl+P`/`Ctrl+N` moves selection, `←`/`→`/`h`/`l` cycles
  panes, `Enter`/`Space` picks, and `Esc`/`q`/`Left ⌘` closes.
- **Appearance**: gruvbox dark/light over Ghostty; neutral macOS light/dark over
  all other apps.

**Shortcuts pane** (the HUD's, from `home/.hammerspoon/shortcuts_registry.lua`):
The read-only list of every active Hammerspoon keyboard shortcut and trigger
registered in `shortcuts_registry.lua`, plus any live `hs.hotkey` bound outside
it. Reached from the HUD only.
