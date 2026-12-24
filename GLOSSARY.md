# Glossary

Shared vocabulary for this dotfiles repo and its desktop UI pieces; `README.md` explains
how the pieces work.

## Dotfiles

**Install**:
Making `$HOME` on a machine point at this repo: links for everything under `home/`, plus
the few files that are appended to or copied, and the agent CLIs fetched from their
vendors where missing. Done by `scripts/setup_user_symlinks.sh`,
which with its parts in `scripts/setup_user_symlinks.d/` is also the authoritative map
of what goes where.
_Avoid_: Setup, bootstrap, link

**Update**:
Bringing a machine's clone to the latest published state on origin and then running an
**Install**, so files added since get linked. Done by `scripts/update.sh` (alias `dotup`)
on the machine being updated: nothing is pushed into a machine from elsewhere.
_Avoid_: Sync, pull (the git step is only half of it)

**Machine-local file**:
A file that lives on one machine only and is in no repo, written there by hand or by a
tool: the git email in `~/.gitconfig`, the theme links that `scripts/appearance.sh`
points, fish universal variables. The tracked counterpart includes or requires it. A
reinstall of the machine loses it.
_Avoid_: Private (that means the **Private repo**), per-machine (that one is in a repo)

**Theme**:
The colour scheme every program draws in, `gruvbox` or `flexoki`: the one word in the
tracked file `theme`, put on screen by `scripts/theme.sh`. Each has a light and a dark
variant; which of the two is on is the **Appearance**.
_Avoid_: Theme for light or dark

**Appearance**:
Light or dark, as the system or the attached terminal has it. A machine's own state,
in no tracked file; `scripts/appearance.sh` carries it to what cannot follow it.
_Avoid_: Mode, theme

**Machine name**:
The short name a machine goes by wherever it is shown: fish's prompt, the tmux bar
(`(<machine>) [<session>]`), claude sessions (`<machine>/<session>`, and
`<machine>-<two words>` where Claude Code makes a name up), phone notifications. It is
the line of the **Per-machine file** `~/.config/dotfiles/machine-name` where there is
one, else the host name up to its first dot; `scripts/machine_name.sh` prints it. A
`/rename` in a claude session keeps it in front, and the folders after it, the first of
which is the session's own name (`mbp/backend` and `mbp/backend/bug-441` both become
`mbp/backend/<new name>`), and a `/clear` drops that new name again (`mbp/backend`): the
mod `home/.claude/mods/session-rename/`. From then the session goes by a name its tmux
or Rex session does not share; its phone notifications show both.
_Avoid_: Host name (the system's own, a generic `Mac` on a Mac), and the `<name>` of
`machines/<name>/` (the key the **Install** finds a machine's files by)

**Per-machine file**:
A file for one machine only that is kept in the personal **Private repo**, under
`machines/<name>/home/`, and linked by the **Install** to the same path under that
machine's `$HOME`: `~/.ssh/local_config`, `~/.hammerspoon/local_hammerspoon.lua`,
`~/.config/claude-tmux/remote-control-dir` (and `claude-rex`'s),
`~/.config/dotfiles/machine-name`. An
**Update** carries it, and a reinstall brings it back. On a machine with no directory
under `machines/`, the same path written by hand is a **Machine-local file**.
_Avoid_: Machine-local (that one is in no repo)

**Private repo**:
One of two optional companion clones for anything that should not be public, updated
alongside this repo when present: `~/.dotfiles-private` (personal: the hunspell word
list, Pushover credentials in `~/.config/pushover/`, and each
machine's own files) and `~/.hov-dotfiles-private` (work: the work log config, internal
documents, hosts).

## Desktop UI

**Panel**:
A floating window of this repo's own page that holds the keyboard while it is up and
closes when it loses it. The **HUD** is one, and so is each **Picker**.
_Avoid_: Overlay, popup, dialog

**HUD**:
The **Panel** of two parts, a **Rail** and a **Pane**, used to switch windows and trigger
quick system actions. Under the **Rail** it shows the date and time (`Thu 10 Dec`,
`14:32`).
_Avoid_: Middle menu, overlay, switcher, popup

**Rail**:
The left-hand vertical column of **Tile**s in the **HUD**.
_Avoid_: Sidebar, left panel, menu

**Tile**:
An item in the **HUD**'s **Rail** that selects a **Pane**, triggers an immediate action,
or both, optionally carrying a **Badge**. It leads with an icon: its app's own where it
stands for one app's windows, a system symbol otherwise.
_Avoid_: Button, card, tab, rail item

**Pane**:
The right-hand content area of the **HUD** displaying the currently selected view (a list
of **Row**s or a read-only view like the **Shortcuts pane**), hidden when an action-only
**Tile** is active.
_Avoid_: Panel (that is the whole window, the **Panel**), right sidebar

**Row**:
A selectable item in a list: in a **Pane** of the **HUD**, such as a window or an
eye-break choice, or in a **Picker**. A Chrome window's is titled by the name it was
given in Chrome (Window > Name Window: `gsuite`) when it has one, else by its tab's
title, and a Rex window's by its session (`dotfiles`). Live window states
sit as a trailing symbol on the right: an amber bell for a Ghostty bell, a red camera
or mic for a recording Chrome window, and a neutral speaker for one playing audio.
_Avoid_: Item, entry, option

**Window set**:
The tabs a named Chrome window opens with: a folder of that name (`gsuite`) in the
`Windows` folder on the bookmarks bar, opened and saved from the popup of
`chrome_extensions/hud/`.
_Avoid_: Tab group, session, workspace

**Tag**:
A word under the title in a window's **Row** saying where the window belongs when its app
alone does not: a Ghostty or Rex window's **Machine name** (`mbp`), where the machine has
no **Emblem**. A Rex window's is the label in Rex of the host its session is on, so a host
is labelled there by its **Machine name**.
_Avoid_: Label, badge, pill, chip

**Emblem**:
A letter on a colored band across the lower part of a **Row**'s icon, saying what a
**Tag** says where the answer has a color of its own: a Chrome window's profile, as `W`
for `work`, `P` for `personal` or any other profile's initial, on the color picked for
that profile's theme in Chrome (gray where it has none); a Ghostty or Rex window's
**Machine name**, as its initial (`M` for `mbp`), on the color the Mac's
**Per-machine file** `~/.hammerspoon/local_hammerspoon.lua` gives that machine
(`machine_colors`).
_Avoid_: Badge (that is the **Badge**), tag, avatar, ribbon

**Badge**:
A short status or key hint at the right end of a **Tile** or a **Row**: a count, a
countdown (`12m`, or `+9m` once a break is 9 minutes overdue), a state such as `muted`,
or the shortcut that does the same thing. Red wants attention (a short break due or
snoozed, notifications waiting); purple is a long break due.
_Avoid_: Tag (that says where a window belongs), pill, chip

**Shortcuts pane**:
A read-only **Pane** in the **HUD** listing every active desktop shortcut and trigger.
_Avoid_: Cheatsheet, keymap overlay, help menu

**Switch**:
Going to another window with Command held: from the first Command-Tab (every window)
or Command-backtick (the windows of the app in front) until Command comes up, the
**HUD** showing the list meanwhile if the hold lasts.
_Avoid_: Switcher

**windowd**:
The daemon that lists every app's windows across all Spaces, in the order they were last
used, and brings any one forward. The **HUD**, each **Switch** and the Dock-icon walk ask
it through `home/.hammerspoon/windowd.lua`. It has a repo of its own,
<https://github.com/hovnatan/windowd>.
_Avoid_: AltTab (the app it replaced here), window server (that is macOS's)

**Dwell**:
How long a window must keep the focus before **windowd** counts it as used: 2 s here
(the **Install** sets it, `scripts/setup_user_symlinks.d/macos.sh`), so a glance at one
window on the way to another leaves the order as it was.
_Avoid_: Delay, debounce, timeout

**Picker**:
A **Panel** holding a single list (no **Rail**) for picking one **Row** and returning
focus, such as confirming a Ghostty remote image upload.
_Avoid_: Chooser, dialog, prompt, menu

**Toast**:
A brief, non-interactive status or error notification styled to match the **HUD** (such
as upload progress, mic state, or module failures).
_Avoid_: Alert, banner, notification, popup

**Edge tab**:
A floating, non-activating tab protruding inward from the right edge of the screen to
surface an ambient, clickable reminder or status — currently used for overdue eye breaks.
_Avoid_: Badge, sticky note, side tab, tab

**Menu-bar pill**:
A colored, rounded patch behind a short status word in the macOS menu bar, marking an
active or overdue state (such as `MUTE`, `TALK`, or an overdue eye break); clicking it
either toggles the state directly or opens a menu of related actions.
_Avoid_: Menu-bar badge, status icon, chip, indicator

**Break screen**:
The full-screen cover an eye break puts over every display while it runs, with the date
and time, its countdown and its Cancel, Close and Lock buttons.
_Avoid_: Overlay, lock screen, popup
