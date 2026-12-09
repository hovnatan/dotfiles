-- The numbered switch keys of cmd_switcher.lua (Cmd+1 Ghostty, Cmd+2 Chrome,
-- Cmd+3 Slack) and hud.lua against Hammerspoon doubles: each switches over its
-- app's windows whatever app is in front, and another one pressed mid-hold
-- turns the HUD to its own. Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, loadMod, flick, holdSwitch, releaseOn, test = h.eq, h.loadMod, h.flick, h.holdSwitch, h.releaseOn, h.test
local press, GHOSTTY_APP, CHROME_APP, SLACK_APP, recentWindows =
  d.press, d.GHOSTTY_APP, d.CHROME_APP, d.SLACK_APP, d.recentWindows

local function lastAsked()
  return d.world.asked[#d.world.asked]
end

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
  eq(d.world.lastPayload.panes.app_windows.title, "Slack Windows", "pane titled Slack Windows")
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
