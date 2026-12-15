-- Rex's server reads this file, and only at `rex config reload`. It holds key
-- bindings, actions and resume rules; the font, themes and shell are the
-- app's own settings, which the actions below write.

-- Cmd-J / Cmd-K: previous / next tab, as they are the previous / next tmux
-- window in Ghostty (home/.config/ghostty/config). Cmd-K is Rex's session
-- picker by default, so that moves to Shift-Cmd-K.
rex.bind("cmd+j", "client.tab.previous")
rex.bind("cmd+k", "client.tab.next")
rex.bind("shift+cmd+k", "session.switch")
-- Ctrl-Cmd-J / Ctrl-Cmd-K: one level out, the previous / next session, as
-- they are Ghostty's own tabs there.
rex.bind("ctrl+cmd+j", "session.previous")
rex.bind("ctrl+cmd+k", "session.next")
-- Ctrl-M is Enter, as on any terminal: `rex send-key ctrl+m` delivers no
-- byte to a pane (Rex 1.0.1), where Enter delivers CR.
rex.bind("ctrl+m", "pane.send_key", { key = "enter" })
-- Copy mode's / searches up and ? down, as in tmux
-- (home/.config/tmux/keys.conf). Rex's docs do not name the mode its
-- copy-mode keys are in: "copy" was found by trying it (Rex for Mac 1.0.0).
rex.bind("copy//", "pane.copy_mode.search", { direction = "backward" })
rex.bind("copy/shift+/", "pane.copy_mode.search", { direction = "forward" })

-- Ctrl-U / Ctrl-D, as in tmux (home/.config/tmux/keys.conf). A full-screen
-- claude scrolls its conversation by them: it gets PgUp and PgDn. One drawing
-- on the normal screen gets Delete for Ctrl-D, whose second press would quit
-- it. At a prompt Ctrl-U opens copy mode half a page up, where both keys move
-- by that step already. Any other program gets the key itself.
local function terminal(method, args)
  return assert(rex.block.call("com.superlogical.terminal", method, args))
end

-- By argv[0]: on macOS the process is named after its binary, a version.
local function runs_claude()
  local foreground = terminal("process").foreground
  return foreground ~= nil and (foreground.argv0 or ""):match("[^/]*$") == "claude"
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
    elseif runs_claude() then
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
  if runs_claude() then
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
    rex.client.queue("client.setting.interface.tabs.shell_icon_theme", { value = "default" })
    rex.client.queue("client.setting.interface.tabs.color", { value = "always" })
    rex.client.queue("client.setting.interface.tabs.count", { value = 4 })
    -- fish reads no POSIX startup files, so a login zsh runs first for its
    -- environment (Nix, Homebrew, ~/.profile) and execs fish, the last command
    -- of its -c. No quotes: how Rex splits this string is not documented.
    rex.client.queue("client.setting.terminal.shell.command", { value = "/bin/zsh -l -c fish" })
  end,
})

-- Rex ships no Gruvbox, so both palettes are imported from Ghostty's bundle.
-- An action of its own, so that applying the settings again imports nothing.
local ghostty_themes = "/Applications/Ghostty.app/Contents/Resources/ghostty/themes/"

rex.action({
  name = "gruvbox_themes",
  title = "Import Gruvbox Themes",
  run = function()
    rex.client.queue("client.theme.import", { path = ghostty_themes .. "Gruvbox Light" })
    rex.client.queue("client.theme.import", { path = ghostty_themes .. "Gruvbox Dark" })
    rex.client.queue("client.setting.themes.light.palette", { value = "Gruvbox Light" })
    rex.client.queue("client.setting.themes.dark.palette", { value = "Gruvbox Dark" })
  end,
})

-- extrakto, as prefix Tab is in tmux (home/.config/tmux/keys.conf): fzf in a
-- floating pane over the words, paths and URLs of the tab's panes. Enter
-- inserts into the pane it was opened from, Tab copies. The plugin is built
-- by nix/rex-extrakto.nix, and this file fails to load, naming the path, on
-- a machine whose Nix profile lacks it. mode "dev" runs the helpers beside
-- the plugin's Lua and never downloads a release in their place.
local extrakto = dofile(os.getenv("HOME") .. "/.nix-profile/share/rex-plugins/rex-extrakto/init.lua")
extrakto.setup({ mode = "dev", scope = "tab", bind = false })
rex.bind("shift+cmd+f", "rex_extrakto")
-- Whole lines of the focused pane alone.
rex.bind("alt+shift+cmd+e", "rex_extrakto_lines")
