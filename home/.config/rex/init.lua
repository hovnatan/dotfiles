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

-- What home/.config/ghostty/config sets for Ghostty. Rex keeps these in the
-- app's own settings and has no setting for them in this file, so actions
-- write them, run from the command palette once a Mac. From outside the app
-- (`rex do`) they need Remote Control on in its settings.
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
    -- Glass draws each pane as a translucent material, which dulled the
    -- theme's background (#fbf1c7 came out #f2eaca).
    rex.client.queue("client.setting.interface.appearance.style", { value = "classic" })
    -- No title row over each pane; fish's prompt already shows the directory.
    rex.client.queue("client.setting.interface.panes.headers", { value = "hidden" })
    -- As little frame as Rex allows: its tighter pane surface and spacing, and
    -- no coloured edge on the focused pane, which the others dimming still tells.
    rex.client.queue("client.setting.interface.panes.density", { value = "compact" })
    rex.client.queue("client.setting.interface.active_panes.active_border", { value = false })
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
