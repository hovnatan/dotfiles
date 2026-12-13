-- The switches of cmd_switcher.lua over one app's windows, and hud.lua, against
-- Hammerspoon doubles: Cmd+` over the app in front (Zathura's viewers are one
-- app), the numbered keys over theirs, and another switch key pressed mid-hold.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, loadMod, lastAsked, say, flick, holdSwitch, releaseOn, test =
  h.eq, h.loadMod, h.lastAsked, h.say, h.flick, h.holdSwitch, h.releaseOn, h.test
local cmdDown, cmdUp, press, recentWindows = d.cmdDown, d.cmdUp, d.press, d.recentWindows
local HAMMERSPOON_APP, GHOSTTY_APP, CHROME_APP, SLACK_APP = d.HAMMERSPOON_APP, d.GHOSTTY_APP, d.CHROME_APP, d.SLACK_APP
local ZATHURA_APP, viewerWindow, VIEWER_WINDOWS = d.ZATHURA_APP, d.viewerWindow, d.VIEWER_WINDOWS

test("Cmd+` opens Ghostty, Chrome, or contextual app_windows over a 1-window 3rd app", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "Cmd+` over Ghostty opens ghostty_windows")
  eq(d.world.lastPayload.switchMode, "⌘`", "Cmd+` sets switchMode indicator")
  eq(d.world.lastPayload.panes.ghostty_windows.selected, 1, "2nd Ghostty window (id 102) selected")
  releaseOn("ghostty_windows", "102")
  assert(lastAsked() == "focus 102", "focused 2nd Ghostty window")

  local twoChromes = {
    { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 0 },
    { id = 202, title = "Mail", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  }
  mod = loadMod({ frontApp = CHROME_APP, underPid = 20, windows = twoChromes })
  holdSwitch("`")
  eq(d.world.lastPayload.activePane, "chrome_windows", "Cmd+` over Chrome opens chrome_windows")
  eq(d.world.lastPayload.panes.chrome_windows.selected, 1, "2nd Chrome window (id 202) selected")
  releaseOn("chrome_windows", "202")
  assert(lastAsked() == "focus 202", "focused 2nd Chrome window")

  -- Cmd+` selects the app even when it has only one window.
  mod = loadMod({ frontApp = SLACK_APP, underPid = 30 })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open over 1-window Slack")
  eq(d.world.lastPayload.activePane, "app_windows", "opens contextual app_windows")
  eq(#d.world.lastPayload.panes.app_windows.rows, 1, "holds Slack's 1 window")
  releaseOn("app_windows", "301")
  assert(lastAsked() == "focus 301", "focused Slack window")
end)

test("an app with no bundle ID has a Tile and an empty pane, which Cmd+` opens on", function()
  local bare = d.makeApp(50, nil, "Scratch")
  local mod = loadMod({ frontApp = bare })
  mod.open({ x = 800, y = 400 }, bare)
  eq(h.tile("app_windows").title, "Scratch", "the Tile is the app's")
  eq(#d.world.lastPayload.panes.app_windows.rows, 0, "no window is listed as its own")
  eq(d.world.lastPayload.activePane, "all_windows", "so it opens on All Windows")

  loadMod({ frontApp = bare })
  holdSwitch("`")
  eq(d.world.lastPayload.activePane, "app_windows", "Cmd+` is over its windows all the same")
end)

test("Cmd+` with the HUD up is over the windows of the app it is up over, not Hammerspoon's", function()
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  -- A Left Command tap: the HUD is up, and Hammerspoon in front.
  cmdDown()
  d.world.now = d.world.now + 0.08
  cmdUp()
  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened by the tap")
  eq(d.world.frontApp, HAMMERSPOON_APP, "Hammerspoon is in front while it is up")

  d.world.now = d.world.now + 1.7
  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  d.world.listTimer.fire()
  eq(d.world.lastPayload.switchMode, "⌘`", "the HUD turns to the switch")
  eq(h.tile("app_windows").title, "Zathura", "contextual tile is titled after the app the HUD is up over")
  eq(h.tile("app_windows").sub, nil, "contextual tile carries no filler sub")
  eq(#d.world.lastPayload.panes.app_windows.rows, 3, "its windows")
  eq(d.world.lastPayload.panes.app_windows.selected, 1, "on the one before")
  releaseOn("app_windows", "501")
  assert(lastAsked() == "focus 501", "and brings that one forward")
end)

test("Cmd+` after a break started from the HUD is over the app the HUD was up over, not Hammerspoon", function()
  for _, start in ipairs({
    { action = "run", id = "eye_break_due" },
    { action = "pick", pane = "eye_breaks", id = "short" },
  }) do
    local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    say(start)
    holdSwitch("`")
    eq(d.world.lastPayload.activePane, "ghostty_windows", "over the app the HUD was up over")
    eq(#d.world.lastPayload.panes.ghostty_windows.rows, 2, "its windows")
  end
end)

test("flicking Cmd+` on a 0-window app while HUD is open closes the HUD", function()
  local mod = loadMod({ frontApp = SLACK_APP, underPid = 30, windows = {} })
  mod.open({ x = 800, y = 400 }, SLACK_APP)
  assert(mod.isOpen(), "HUD open")

  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  cmdUp()
  d.world.listTimer.fire()
  assert(not mod.isOpen(), "HUD closed after 0-window flick")
  eq(d.world.activated[1], "com.tinyspeck.slackmacgap", "previous app restored")
end)

test("Cmd+` over a Zathura viewer switches among the viewers like any app's windows", function()
  -- A flick: the viewer in front before this one.
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  d.world.listTimer.fire()
  cmdUp()
  d.world.listTimer.fire()
  assert(lastAsked() == "focus 501", "focused the viewer before this one")
  assert(not mod.isOpen(), "no HUD on a flick")

  -- Held: the HUD, on the viewers.
  mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open over the viewer")
  eq(d.world.lastPayload.activePane, "app_windows", "on App windows")
  local rows = d.world.lastPayload.panes.app_windows.rows
  eq(#rows, 3, "every viewer is a row, though each is a process of its own")
  eq(rows[1].id .. " " .. rows[2].id .. " " .. rows[3].id, "503 501 502", "the most recent first")
  eq(rows[1].title, "paper 503.pdf", "a viewer's row is the file's name, not the path that would hide it")
  eq(d.world.lastPayload.panes.all_windows.rows[1].title, "paper 503.pdf", "in All windows too")
  eq(d.world.lastPayload.panes.all_windows.rows[2].title, "vm/api", "another app's title with a slash is left alone")
  eq(d.world.lastPayload.panes.app_windows.selected, 1, "on the viewer before this one")
  releaseOn("app_windows", "502")
  assert(lastAsked() == "focus 502", "focused the viewer the page had selected")
end)

test("a Zathura title that is no path is shown as it is", function()
  local windows = { viewerWindow(503, 0), viewerWindow(501, 1) }
  windows[1].title = "zathura"
  windows[2].title = "~/books/paper 501.pdf"
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = windows })
  mod.open({ x = 800, y = 400 }, ZATHURA_APP)
  local rows = d.world.lastPayload.panes.app_windows.rows
  eq(rows[1].title, "zathura", "a viewer with no document")
  eq(rows[2].title, "paper 501.pdf", "a path from the home directory")
end)

test("Tab during Cmd+` switches the open HUD to All Windows, then steps there", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, windows = recentWindows(101, 201, 102) })
  holdSwitch("`")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "starts on the app")
  d.world.showTimer = nil
  eq(press("tab"), true, "Tab swallowed")
  d.world.listTimer.fire()
  eq(d.world.lastPayload.activePane, "all_windows", "Tab switches lists")
  eq(d.world.showTimer, nil, "no second delay")
  eq(d.world.lastPayload.switchMode, "⌘⇥", "indicator follows Tab")
  eq(d.world.lastPayload.panes.all_windows.selected, 1, "previous window across all apps")
  eq(press("tab"), true, "repeat Tab swallowed")
  eq(d.world.scripts[#d.world.scripts], "moveSelection(...[1])", "repeat Tab steps forward")
  releaseOn("all_windows", "102")
  eq(lastAsked(), "focus 102", "release commits the stepped row")
  assert(not mod.isOpen(), "release closes the HUD")
end)

test("backtick during Cmd+Tab returns to the original app's windows", function()
  loadMod({ frontApp = GHOSTTY_APP, windows = recentWindows(101, 201, 102) })
  holdSwitch("tab")
  eq(press("`"), true, "backtick swallowed")
  d.world.listTimer.fire()
  eq(d.world.lastPayload.activePane, "ghostty_windows", "backtick switches lists")
  eq(d.world.lastPayload.switchMode, "⌘`", "indicator follows backtick")
  releaseOn("ghostty_windows", "102")
  eq(lastAsked(), "focus 102", "release commits the app window")
end)

test("releasing Cmd immediately after Tab during Cmd+` picks the previous window across apps", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, windows = recentWindows(101, 201, 102) })
  holdSwitch("`")
  eq(press("tab"), true, "Tab swallowed")
  cmdUp()
  d.world.listTimer.fire()
  eq(lastAsked(), "focus 201", "release before the new list arrives picks Chrome")
  assert(not mod.isOpen(), "release closes the HUD")
end)

test("Cmd+1 from Chrome switches over the Ghostty windows, from the most recent", function()
  local windows = recentWindows(201, 101, 202, 102)

  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20, windows = windows })
  flick("1")
  assert(not mod.isOpen(), "no HUD on Cmd+1 flick")
  eq(lastAsked(), "focus 101", "a flick focuses the most recent Ghostty window")

  mod = loadMod({ frontApp = CHROME_APP, underPid = 20, windows = windows })
  holdSwitch("1")
  assert(mod.isOpen(), "HUD open on Cmd+1 hold")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "Cmd+1 opens ghostty_windows from Chrome")
  eq(d.world.lastPayload.switchMode, "⌘1", "Cmd+1 sets switchMode indicator")
  eq(d.world.lastPayload.panes.ghostty_windows.selected, 0, "most recent Ghostty window selected when not in Ghostty")
  eq(press("1"), true, "2nd 1 steps forward")
  eq(d.world.scripts[#d.world.scripts], "moveSelection(...[1])", "steps forward inside ghostty_windows")
  releaseOn("ghostty_windows", "102")
  eq(lastAsked(), "focus 102", "focused stepped Ghostty window")

  loadMod({ frontApp = CHROME_APP, underPid = 20, windows = windows })
  flick("1", { "cmd", "shift" })
  eq(lastAsked(), "focus 102", "Shift+Cmd+1 picks least recent Ghostty window")
end)

test("a numbered key over its own app in front starts from the 2nd window, as Cmd+` does", function()
  loadMod({ frontApp = CHROME_APP, underPid = 20, windows = recentWindows(201, 101, 202, 102) })
  holdSwitch("2")
  eq(d.world.lastPayload.activePane, "chrome_windows", "Cmd+2 opens chrome_windows")
  eq(d.world.lastPayload.switchMode, "⌘2", "Cmd+2 sets switchMode indicator")
  eq(d.world.lastPayload.panes.chrome_windows.selected, 1, "2nd Chrome window selected when Chrome is current")
  releaseOn("chrome_windows", "202")
  eq(lastAsked(), "focus 202", "focused 2nd Chrome window")

  loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = recentWindows(101, 201, 102, 202) })
  holdSwitch("1")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "Cmd+1 in Ghostty opens ghostty_windows")
  eq(d.world.lastPayload.panes.ghostty_windows.selected, 1, "2nd Ghostty window selected when Ghostty is current")
end)

test("another numbered key mid-hold turns the open HUD to its app's windows", function()
  loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = recentWindows(101, 201, 102, 202) })
  holdSwitch("1")
  eq(press("2"), true, "2 during Cmd+1 switch swallowed")
  d.world.listTimer.fire()
  eq(d.world.lastPayload.activePane, "chrome_windows", "switched live to chrome_windows")
  eq(d.world.lastPayload.switchMode, "⌘2", "switchMode updated to Cmd+2")
  eq(d.world.lastPayload.panes.chrome_windows.selected, 0, "top Chrome window selected")
  releaseOn("chrome_windows", "201")
  eq(lastAsked(), "focus 201", "focused top Chrome window")
end)

test("another numbered key while the HUD's render is in flight turns it with no delay", function()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    windows = recentWindows(101, 201, 102, 202),
    deferRender = true,
  })
  holdSwitch("1")
  assert(not mod.isOpen(), "render() is still in flight")
  d.world.showTimer = nil
  eq(press("2"), true, "2 during the render swallowed")
  d.world.listTimer.fire()
  eq(d.world.showTimer, nil, "no SHOW_DELAY for the switch that took over")
  eq(d.world.lastPayload.activePane, "chrome_windows", "rendered again on chrome_windows")
end)

test("Cmd+3 switches over the Slack windows in the contextual app_windows pane", function()
  local windows = recentWindows(101, 301, 302)

  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = windows })
  flick("3")
  assert(not mod.isOpen(), "no HUD on Cmd+3 flick")
  eq(lastAsked(), "focus 301", "a flick focuses the most recent Slack window")

  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = windows })
  holdSwitch("3")
  assert(mod.isOpen(), "HUD open on Cmd+3 hold")
  eq(d.world.lastPayload.activePane, "app_windows", "Cmd+3 opens contextual app_windows")
  eq(d.world.lastPayload.panes.app_windows.searchTitle, "Slack Windows", "search names the contextual app")
  eq(d.world.lastPayload.switchMode, "⌘3", "Cmd+3 sets switchMode indicator")
  eq(#d.world.lastPayload.panes.app_windows.rows, 2, "lists both Slack windows")
  eq(d.world.lastPayload.panes.app_windows.selected, 0, "top Slack window selected when not in Slack")
  eq(press("escape"), true, "Esc swallowed")
  assert(not mod.isOpen(), "HUD closed on Esc")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "restored Ghostty, not Slack")

  loadMod({ frontApp = SLACK_APP, underPid = 30, windows = recentWindows(301, 101, 302) })
  holdSwitch("3")
  eq(d.world.lastPayload.activePane, "app_windows", "Cmd+3 in Slack opens app_windows")
  eq(d.world.lastPayload.panes.app_windows.selected, 1, "2nd Slack window selected when Slack is current")
  releaseOn("app_windows", "302")
  eq(lastAsked(), "focus 302", "focused 2nd Slack window")
end)

h.finish()
