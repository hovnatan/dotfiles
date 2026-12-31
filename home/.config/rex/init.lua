-- Rex's server reads this file, and only at `rex config reload`. It holds key
-- bindings, actions and resume rules; the font, themes and shell are the
-- app's own settings, which the actions below write.

-- Cmd-J / Cmd-K: previous / next tab, as they are the previous / next tmux
-- window in Ghostty (home/.config/ghostty/config). Cmd-K is Rex's session
-- picker by default, so that moves to Shift-Cmd-O.
rex.bind("cmd+j", "client.tab.previous")
rex.bind("cmd+k", "client.tab.next")
rex.bind("shift+cmd+o", "session.switch")
-- Alt-Shift-J / Alt-Shift-K: the tab itself moves. Not Shift-Cmd: Homerow
-- (3.0.0) has both of those and keeps them from an app it ignores too.
rex.bind("alt+shift+j", "client.tab.move.backward")
rex.bind("alt+shift+k", "client.tab.move.forward")
-- Ctrl-Cmd-J / Ctrl-Cmd-K: one level out, the previous / next session, as
-- they are Ghostty's own tabs there.
rex.bind("ctrl+cmd+j", "session.previous")
rex.bind("ctrl+cmd+k", "session.next")
-- Ctrl-M is Enter, as on any terminal: zsh's prompt gets no byte for it
-- otherwise (Rex 1.0.1). Programs cannot bind it as a key of its own.
rex.bind("ctrl+m", "pane.send_key", { key = "enter" })
-- Copy mode's / searches up and ? down, as in tmux
-- (home/.config/tmux/keys.conf). Rex's docs do not name the mode its
-- copy-mode keys are in: "copy" was found by trying it (Rex for Mac 1.0.0).
rex.bind("copy//", "pane.copy_mode.search", { direction = "backward" })
rex.bind("copy/shift+/", "pane.copy_mode.search", { direction = "forward" })
-- Cmd-Up / Cmd-Down (and [ / ] in copy mode): previous / next shell prompt
-- (OSC 133), matching Ghostty/tmux (home/.config/tmux/keys.conf).
rex.bind("cmd+up", "client.prompt.previous")
rex.bind("cmd+down", "client.prompt.next")
rex.bind("copy/[", "client.prompt.previous")
rex.bind("copy/]", "client.prompt.next")
-- And its Y: the selection, pasted at the cursor.
rex.action({
  name = "yank_and_paste",
  title = "Copy the Selection and Paste It",
  run = function()
    rex.client.queue("pane.copy_mode.yank")
    rex.client.queue("pane.paste")
  end,
})
rex.bind("copy/shift+y", "yank_and_paste")

-- Ctrl-U / Ctrl-D, as in tmux (home/.config/tmux/keys.conf). A full-screen
-- coding agent (claude, agy, codex) scrolls its conversation by them: it gets
-- PgUp and PgDn. One drawing on the normal screen gets Delete for Ctrl-D so a
-- stray press does not quit it. At a prompt Ctrl-U opens copy mode half a page
-- up, where both keys move by that step already. Any other program gets the
-- key itself.
local function terminal(method, args)
  return assert(rex.block.call("com.superlogical.terminal", method, args))
end

local scroll_agents = { claude = true, agy = true, codex = true }

-- By argv[0]: on macOS claude's process can be named after its binary, a version.
local function runs_agent()
  local foreground = terminal("process").foreground
  return foreground ~= nil and scroll_agents[(foreground.argv0 or ""):match("[^/]*$")] == true
end

local function full_screen()
  return terminal("modes").screen == "alternate"
end

-- An action, where Ctrl-D is a function: only an action can have the app open
-- copy mode (Rex 1.0.1), and only a function can decline its key, so this one
-- sends Ctrl-U on itself.
rex.action({
  name = "scroll_up",
  title = "Scroll Up Half a Page",
  repeats = true,
  run = function(ctx)
    if not full_screen() then
      rex.client.queue("pane.copy_mode.enter")
      rex.client.queue("pane.copy_mode.move", { to = "half_page_up" })
    elseif runs_agent() then
      terminal("write", { data = "\27[5~" })
    else
      local key = { key = "key_u", mods = "ctrl", unshifted_codepoint = ("u"):byte(), action = "press" }
      assert(rex.call("block.event", {
        session_id = ctx.session_id,
        block_id = ctx.block_id,
        event = { type = "key", payload = key },
      }))
    end
  end,
})
rex.bind("ctrl+u", "scroll_up")

rex.bind("ctrl+d", function()
  if runs_agent() then
    terminal("write", { data = full_screen() and "\27[6~" or "\27[3~" })
    return true
  end
end)

-- What home/.config/ghostty/config sets for Ghostty, and Rex's own look. Rex
-- keeps these in the app's own settings and has no setting for them in this
-- file, so actions write them, run from the command palette once a Mac. From
-- outside the app (`rex do`) they need Remote Control on in its settings.
rex.action({
  name = "ghostty_settings",
  title = "Apply Ghostty Settings",
  run = function()
    rex.client.queue("client.setting.terminal.typography.font", { value = "SF Mono" })
    rex.client.queue("client.setting.terminal.typography.size", { value = 15 })
    -- Per cent added to the font's own line height: adjust-cell-height.
    rex.client.queue("client.setting.terminal.typography.line_height", { value = 12 })
    -- font-thicken
    rex.client.queue("client.setting.terminal.advanced_fonts.smoothing", { value = true })
    -- Ghostty draws the theme's colours as they are: sRGB, no contrast correction.
    rex.client.queue("client.setting.terminal.colors.contrast", { value = false })
    rex.client.queue("client.setting.terminal.colors.display_p3", { value = false })
    -- window-padding-x and -y, in points. window-padding-color stays Rex's
    -- own: Ghostty's is there for the tmux bar, and Rex has none.
    rex.client.queue("client.setting.interface.pane_padding.horizontal", { value = 12 })
    rex.client.queue("client.setting.interface.pane_padding.vertical", { value = 6 })
    -- copy-on-select
    rex.client.queue("client.setting.terminal.selection.copy_on_select", { value = true })
    -- Glass draws each pane as a translucent material, which dulled the
    -- theme's background (#fbf1c7 came out #f2eaca).
    rex.client.queue("client.setting.interface.appearance.style", { value = "classic" })
    -- The rest of the look was chosen in the app's Settings and read back
    -- from its preferences, the actions being write-only:
    -- `defaults read com.superlogical.rex` (Workspace.* there).
    rex.client.queue("client.setting.interface.toolbar.auto_hide_toolbar", { value = "always_show" })
    rex.client.queue("client.setting.interface.panes.density", { value = "compact" })
    rex.client.queue("client.setting.interface.panes.headers", { value = "on_hover" })
    rex.client.queue("client.setting.interface.active_panes.active_border", { value = true })
    rex.client.queue("client.setting.interface.active_panes.active_border_color", { value = "accent" })
    -- Per cent, where the preferences hold a fraction (0.5).
    rex.client.queue("client.setting.interface.active_panes.active_border_opacity", { value = 50 })
    rex.client.queue("client.setting.interface.splits_focus.focus_follows_mouse", { value = false })
    -- On, it overrides the ratio a split asks for (the grammar pane's 40%).
    rex.client.queue("client.setting.interface.splits_focus.autobalance", { value = false })
    rex.client.queue("client.setting.interface.tabs.shell_icon_theme", { value = "default" })
    rex.client.queue("client.setting.interface.tabs.color", { value = "always" })
    rex.client.queue("client.setting.interface.tabs.count", { value = 4 })
    -- fish reads no POSIX startup files, so a login zsh runs first for its
    -- environment (Nix, Homebrew, ~/.profile) and execs fish, the last command
    -- of its -c. No quotes: how Rex splits this string is not documented.
    rex.client.queue("client.setting.terminal.shell.command", { value = "/bin/zsh -l -c fish" })
  end,
})

-- The theme that ~/.dotfiles/theme names. Rex ships neither, so its palettes are
-- imported from Ghostty's bundle, once a Mac for each theme: an action of its own,
-- as a second import would add them again. scripts/theme.sh runs apply_theme.
local palettes = { gruvbox = "Gruvbox", flexoki = "Flexoki" }

local function theme_palette()
  local path = os.getenv("HOME") .. "/.dotfiles/theme"
  local file = assert(io.open(path))
  local name = file:read("*l")
  file:close()
  return assert(palettes[name], path .. " says " .. tostring(name) .. ": it takes gruvbox or flexoki")
end

rex.action({
  name = "import_theme",
  title = "Import the Dotfiles Theme",
  run = function()
    local path = "/Applications/Ghostty.app/Contents/Resources/ghostty/themes/" .. theme_palette()
    rex.client.queue("client.theme.import", { path = path .. " Light" })
    rex.client.queue("client.theme.import", { path = path .. " Dark" })
  end,
})

rex.action({
  name = "apply_theme",
  title = "Apply the Dotfiles Theme",
  run = function()
    local palette = theme_palette()
    rex.client.queue("client.setting.themes.light.palette", { value = palette .. " Light" })
    rex.client.queue("client.setting.themes.dark.palette", { value = palette .. " Dark" })
  end,
})

-- extrakto, as prefix Tab is in tmux (home/.config/tmux/keys.conf): fzf in a
-- floating pane over the words, paths and URLs on the tab's panes, with the
-- tmux one's keys (extrakto_help.md). The picker runs where the session is,
-- so sh finds it and its tools (nix/packages.nix) under that machine's HOME,
-- which this file, read on the Mac, does not know. login = false: a login
-- start takes HOME from the user database, not from the server.
local extrakto_picker = [[PATH="$HOME/.nix-profile/bin:${REX_BIN_DIR:+$REX_BIN_DIR:}$PATH"
exec python3 -S "$HOME/.dotfiles/home/.config/rex/extrakto_rex.py" "$1"]]

local function describe(block_id)
  return assert(rex.session.describe_block({ block_id = block_id })).block
end

rex.action({
  name = "extrakto",
  title = "Extract Terminal Text",
  description = "Search the words, paths, URLs and lines on screen: Enter inserts, Tab copies.",
  run = function(ctx)
    if describe(ctx.block_id).label == "extrakto" then
      assert(rex.call("block.close", { session_id = ctx.session_id, block_id = ctx.block_id }))
      return
    end
    assert(rex.session.new_layer({
      bounds = { 0.05, 0.05, 0.9, 0.9 },
      focus = true,
      layout = {
        block = {
          flavor = "com.superlogical.terminal.shell",
          label = "extrakto",
          options = {
            shell = "none",
            login = false,
            command = { "/bin/sh", "-c", extrakto_picker, "sh", ctx.block_id },
          },
        },
      },
    }))
  end,
})
rex.bind("shift+cmd+f", "extrakto")

-- The IDs of the tab after the one that holds block_id, nil when that one is the
-- last, and of the last tab.
local function tab_after(block_id)
  local here, windows = describe(block_id).window_id, assert(rex.session.view({})).windows
  for tab, window in ipairs(windows) do
    if window.window_id == here then
      return windows[tab + 1] and windows[tab + 1].window_id, windows[#windows].window_id
    end
  end
  error("no tab of this session holds " .. block_id)
end

-- Has the app do `action`, which makes a tab and shows it, and puts that tab
-- after the one that holds block_id. The app has to make it: it (1.0.2) keeps
-- showing its own tab when an action run by its key makes another active on the
-- server. It makes it only between actions, so what moves the tab is one of its
-- own that never waits: with no tab yet it queues itself again.
local function queue_tab(action, block_id)
  local before, last = tab_after(block_id)
  rex.client.queue(action)
  if before then
    rex.client.queue("place_new_tab", { last = last, before = before, tries = 100 })
  end
end

rex.action({
  name = "new_tab",
  title = "New Tab After This One",
  run = function(ctx)
    if ctx.block_id then
      queue_tab("client.tab.new", ctx.block_id)
    else
      rex.client.queue("client.tab.new")
    end
  end,
})
rex.bind("cmd+t", "new_tab")

rex.action({
  name = "place_new_tab",
  title = "Place New Tab (a step of other actions)",
  args = { last = "string", before = "string", tries = "integer" },
  run = function(_, args)
    local windows = assert(rex.session.view({})).windows
    local newest = windows[#windows].window_id
    if newest ~= args.last then
      assert(rex.session.move_window({ window_id = newest, before_window_id = args.before }))
    elseif args.tries > 1 then
      args.tries = args.tries - 1
      rex.client.queue("place_new_tab", args)
    else
      error("the app opened no tab in this session")
    end
  end,
})

-- Panes to and from other tabs, picked from a list. The keys of Rex's own
-- pane.move_to_tab and pane.move_to_new_tab move the focused pane alone.
local function pane_title(block)
  if block.creator_name ~= "com.superlogical.terminal" then
    return block.label
  end
  local title = terminal("title", { block_id = block.block_id }).title
  if title ~= "" then
    return title
  end
  local foreground = terminal("process", { block_id = block.block_id }).foreground
  return foreground and foreground.name or block.label
end

-- The picker's rows: the panes of here_id's tab, or those of the other tabs. The
-- pane here_id is last, as Enter takes the first.
local function pane_rows(here_id, in_here)
  local here, rows = describe(here_id), {}
  for tab, window in ipairs(assert(rex.session.view({})).windows) do
    local wanted = (window.window_id == here.window_id) == in_here
    for _, layer in ipairs(wanted and window.layers or {}) do
      for _, block in ipairs(layer.blocks) do
        if block.block_id ~= here_id then
          table.insert(rows, { id = block.block_id, title = pane_title(block), detail = "Tab " .. tab })
        end
      end
    end
  end
  if in_here then
    table.insert(rows, { id = here_id, title = pane_title(here), detail = "This pane" })
  end
  return rows
end

-- nil when the picker was closed without a choice.
local function pick_pane(title, rows)
  local picked, why, detail = rex.ui.pick({ title = title, items = rows })
  assert(picked or why == "cancelled" or why == "timeout", detail or why)
  return picked
end

rex.action({
  name = "move_here",
  title = "Move a Tab Here…",
  description = "Pick a pane of another tab: it moves to the right of this one, which keeps the focus.",
  run = function(ctx)
    local others = pane_rows(ctx.block_id, false)
    assert(#others > 0, "this session has no other tab to move here")
    local picked = pick_pane("Move a tab here", others)
    if not picked then
      return
    end
    assert(rex.session.move_block({ block_id = picked, anchor_block_id = ctx.block_id }))
    -- The focus went with the pane.
    assert(rex.session.focus_block({ block_id = ctx.block_id }))
  end,
})

rex.action({
  name = "move_out",
  title = "Move a Pane to a New Tab…",
  description = "Pick a pane of this tab: it gets a tab of its own, right after this one.",
  run = function(ctx)
    local here = pane_rows(ctx.block_id, true)
    assert(#here > 1, "this tab has no other pane")
    local picked = pick_pane("Move a pane to a new tab", here)
    if not picked then
      return
    end
    if picked == ctx.block_id then
      queue_tab("pane.move_to_new_tab", picked)
      return
    end
    -- The app's action moves the focused pane alone. On the server a tab cannot
    -- be made around a pane that exists: it starts with another, closed once the
    -- picked one is beside it.
    local before = tab_after(ctx.block_id)
    local made = assert(rex.session.new_window({
      focus = false,
      layout = {
        block = {
          flavor = "com.superlogical.terminal.shell",
          options = { shell = "none", command = { "/bin/cat" } },
        },
      },
    }))
    assert(rex.session.move_window({ window_id = made.window_id, before_window_id = before }))
    local placeholder = made.block_ids[1]
    local moved, err = rex.session.move_block({ block_id = picked, anchor_block_id = placeholder })
    assert(rex.call("block.close", { session_id = ctx.session_id, block_id = placeholder }))
    assert(moved, err)
  end,
})

rex.action({
  name = "move_this_out",
  title = "Move This Pane to a New Tab After This One",
  run = function(ctx)
    assert(#pane_rows(ctx.block_id, true) > 1, "this tab has no other pane")
    queue_tab("pane.move_to_new_tab", ctx.block_id)
  end,
})

rex.action({
  name = "search_history",
  title = "Search Up the History",
  run = function()
    rex.client.queue("pane.copy_mode.enter")
    rex.client.queue("pane.copy_mode.search", { direction = "backward" })
  end,
})

-- The rest of tmux's prefix keys (home/.config/tmux/keys.conf), under the same
-- Ctrl-A. Not the same as there: tabs count from 1, x does not ask
-- (Shift-Cmd-T reopens the pane), l goes back through the panes last used
-- instead of between two tabs, w cycles the panes and o cycles them backwards
-- (the app, 1.0.2, refuses pane.go_to, its picker, as not available), S hides
-- the sidebar, and Ctrl-S has the sidebar list the tabs whose programs report
-- to Rex, where it went to the next bell (not pane.view_activity: the app,
-- 1.0.0, refuses it as not available).
-- A string and not a function that binds: `rex keymap` and Rex's warnings
-- name the line that calls rex.bind.
local prefix = "ctrl+a>"

rex.bind(prefix .. "ctrl+a", "pane.send_key", { key = "ctrl+a" })

rex.bind(prefix .. "c", "new_tab")
rex.bind(prefix .. "n", "client.tab.next")
rex.bind(prefix .. "p", "client.tab.previous")
for i = 1, 9 do
  rex.bind(prefix .. i, "client.tab.goto", { index = i })
end

rex.bind(prefix .. "shift+\\", "pane.split.right") -- |
rex.bind(prefix .. "-", "pane.split.down")
rex.bind(prefix .. "left", "pane.focus.left")
rex.bind(prefix .. "right", "pane.focus.right")
rex.bind(prefix .. "up", "pane.focus.up")
rex.bind(prefix .. "down", "pane.focus.down")
rex.bind(prefix .. "j", "pane.focus.left")
rex.bind(prefix .. "k", "pane.focus.right")
rex.bind(prefix .. "w", "pane.focus_next")
rex.bind(prefix .. "o", "pane.focus_previous")
rex.bind(prefix .. "l", "client.navigate.back")
rex.bind(prefix .. "z", "pane.zoom")
rex.bind(prefix .. "x", "client.close")
rex.bind(prefix .. "shift+x", "pane.close_others")
rex.bind(prefix .. "m", "move_here")
rex.bind(prefix .. "shift+m", "move_out")
rex.bind(prefix .. "shift+1", "move_this_out") -- !

rex.bind(prefix .. "s", "session.switch")
rex.bind(prefix .. "ctrl+s", "client.sidebar.activity.toggle")
rex.bind(prefix .. "shift+c", "session.new")

rex.bind(prefix .. "[", "pane.copy_mode.enter")
rex.bind(prefix .. "/", "search_history")
rex.bind(prefix .. "]", "pane.paste")
rex.bind(prefix .. "shift+k", "com.superlogical.terminal.clear")
rex.bind(prefix .. "tab", "extrakto")

rex.bind(prefix .. "shift+s", "client.sidebar.toggle")
rex.bind(prefix .. "shift+;", "client.palette.toggle") -- :
rex.bind(prefix .. "r", "client.config.reload")
rex.bind(prefix .. "shift+/", "client.key_hints.show") -- ?
