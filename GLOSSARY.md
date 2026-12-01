# Glossary

Shared vocabulary for the desktop UI pieces and workflows in this repo. For dotfiles
install, update, and machine-file vocabulary, see [CONTEXT.md](CONTEXT.md).

## Desktop UI

**HUD**:
A floating two-part desktop overlay composed of a **Rail** and a **Pane**, used to switch
windows or apps and trigger quick system actions.
_Avoid_: Middle menu, overlay, switcher, popup

**Rail**:
The left-hand vertical column of **Tile**s in the **HUD**.
_Avoid_: Sidebar, left panel, menu

**Tile**:
An item in the **HUD**'s **Rail** that selects a **Pane**, triggers an immediate action,
or both, optionally carrying a live status badge.
_Avoid_: Button, card, tab, rail item

**Pane**:
The right-hand content area of the **HUD** displaying the currently selected view (a list
of **Row**s or a read-only view like the **Shortcuts pane**), hidden when an action-only
**Tile** is active.
_Avoid_: Panel, right sidebar

**Row**:
A selectable item inside a list **Pane** of the **HUD**, such as a window, a pinned app,
or an eye-break choice.
_Avoid_: Item, entry, option

**Shortcuts pane**:
A read-only **Pane** in the **HUD** listing every active desktop shortcut and trigger.
_Avoid_: Cheatsheet, keymap overlay, help menu

**Edge tab**:
A floating, non-activating tab protruding inward from the right edge of the screen to
surface an ambient, clickable reminder or status — currently used for overdue eye breaks.
_Avoid_: Badge, sticky note, side tab, tab

**Menu-bar pill**:
A colored, rounded status chip in the macOS menu bar highlighting an active or overdue
state (such as `MUTE`, `TALK`, or an overdue eye break); clicking it either toggles the
state directly or opens a menu of related actions.
_Avoid_: Menu-bar badge, status icon, chip, indicator

**Picker**:
A standalone single-list choice overlay (no **Rail**) for picking one **Row** and
returning focus, such as confirming a Ghostty remote image upload.
_Avoid_: Chooser, dialog, prompt, menu

**Toast**:
A brief, non-interactive status or error notification styled to match the **HUD** (such
as upload progress, mic state, or module failures).
_Avoid_: Alert, banner, notification, popup
