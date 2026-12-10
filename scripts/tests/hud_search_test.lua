-- Switch-to-Search handoff in cmd_switcher.lua and hud.lua against Hammerspoon
-- doubles: pressing s while Cmd is held during a Switch ends the Switch, shows
-- the HUD without waiting out SHOW_DELAY when it is not shown yet, tells its
-- page to turn to Search, and leaves the HUD open when Cmd comes up. Runs
-- under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, loadMod, holdSwitch, test = h.eq, h.loadMod, h.holdSwitch, h.test
local cmdDown, cmdUp, press, GHOSTTY_APP = d.cmdDown, d.cmdUp, d.press, d.GHOSTTY_APP

test("s while Switch HUD is open ends Switch, calls startSearch, and keeps HUD open on Cmd release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  assert(mod.isOpen(), "HUD open in Switch")
  local askedBefore = #d.world.asked

  eq(press("s"), true, "Cmd+S swallowed during Switch")
  d.world.listTimer.fire()
  eq(d.world.scripts[#d.world.scripts], "startSearch()", "page told to enter Search")

  d.world.listTimer = nil
  local scriptsBefore = #d.world.scripts
  eq(cmdUp(), false, "Cmd up passes")
  eq(d.world.listTimer, nil, "Cmd release does not commit after Search handoff")
  eq(#d.world.scripts, scriptsBefore, "commit() is not sent")
  eq(#d.world.asked, askedBefore, "windowd is not asked")
  assert(mod.isOpen(), "HUD stays open in Search")
  eq(press("down", {}), false, "subsequent keys pass through to the webview")
end)

test("s during SHOW_DELAY cancels the delay and opens the HUD, told to enter Search", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  d.world.listTimer.fire()
  eq(press("tab"), true, "2nd Tab steps to 3rd window")
  assert(not mod.isOpen(), "HUD not shown yet during SHOW_DELAY")

  d.world.listTimer = nil
  eq(press("s"), true, "Cmd+S swallowed during SHOW_DELAY")
  eq(d.world.showTimer.stopped, true, "showTimer cancelled")
  assert(d.world.listTimer, "the search is deferred off the tap")

  -- Releasing Cmd before the search runs must not commit or focus.
  local askedBefore = #d.world.asked
  eq(cmdUp(), false, "Cmd up passes")
  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened")
  eq(d.world.lastPayload.activePane, "all_windows", "opened on all_windows")
  eq(d.world.lastPayload.panes.all_windows.selected, 2, "kept the stepped row (3rd window)")
  eq(d.world.scripts[#d.world.scripts], "startSearch()", "page told to enter Search")
  eq(#d.world.asked, askedBefore, "no window focused on Cmd release")
end)

test("s before the window list returns opens the HUD for Search, though Cmd comes up before the list", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  eq(press("s"), true, "Cmd+S swallowed before list()")
  eq(cmdUp(), false, "Cmd released before list() returns")

  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened instead of focusing directly")
  eq(d.world.showTimer, nil, "no SHOW_DELAY scheduled")
  eq(d.world.lastPayload.activePane, "all_windows", "opened on all_windows")
  eq(d.world.lastPayload.panes.all_windows.selected, 1, "kept 2nd window selected")
  eq(d.world.scripts[#d.world.scripts], "startSearch()", "page told to enter Search")
  eq(press("down", {}), false, "Switch ended so later keys pass through")
end)

test("Cmd let go before the window list returns commits, though s follows before the list", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  eq(cmdUp(), false, "Cmd released before list() returns")
  cmdDown()
  eq(press("s"), true, "Cmd+S swallowed: the switch is not over until the list comes")

  d.world.listTimer.fire()
  assert(not mod.isOpen(), "no HUD: the window came forward")
  assert(d.world.asked[#d.world.asked] == "focus 201", "focused 2nd window (201) directly")
  eq(#d.world.scripts, 0, "the page is told nothing")
end)

test("Cmd+` then s opens Search on ghostty_windows, and Shift+Cmd+S is accepted", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("`", { "cmd", "shift" }), true, "Shift+Cmd+` swallowed")
  d.world.listTimer.fire()
  eq(press("s", { "cmd", "shift" }), true, "Shift+Cmd+S swallowed")
  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "opened on ghostty_windows")
  eq(d.world.scripts[#d.world.scripts], "startSearch()", "page told to enter Search")
end)

test("Ctrl+Cmd+S and Option+Cmd+S do not trigger Search during Switch", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  local scriptsBefore = #d.world.scripts

  eq(press("s", { "cmd", "ctrl" }), false, "Ctrl+Cmd+S not swallowed")
  eq(press("s", { "cmd", "alt" }), false, "Option+Cmd+S not swallowed")
  eq(#d.world.scripts, scriptsBefore, "startSearch() not called")
  assert(mod.isOpen(), "HUD still open in Switch")
end)

test("s while render() is still in flight queues startSearch and prevents Cmd release from cancelling", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, deferRender = true })
  holdSwitch()
  assert(not mod.isOpen(), "render() still in flight")
  assert(d.world.finishRender, "render callback queued")

  eq(press("s"), true, "Cmd+S swallowed while render() is in flight")
  d.world.listTimer.fire()
  eq(d.world.scripts[#d.world.scripts], "startSearch()", "startSearch() queued after render()")

  local askedBefore = #d.world.asked
  d.world.listTimer = nil
  eq(cmdUp(), false, "Cmd up passes")
  eq(d.world.listTimer, nil, "Cmd release does not schedule commit")
  eq(#d.world.asked, askedBefore, "windowd was not asked")

  d.world.finishRender()
  assert(mod.isOpen(), "HUD finishes opening into Search")
end)

test("Shortcuts pane registers HUD rail, search, and navigation keys under HUD group", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local byKey = {}
  for _, g in ipairs(d.world.lastPayload.panes.shortcuts.groups) do
    if g.name == "HUD" then
      for _, item in ipairs(g.items) do
        byKey[item.keys] = item.desc
      end
    end
  end
  for _, key in ipairs({ "B", "E", "M", "G", "C", "W", "A", "N", "/ / ?", "S" }) do
    assert(byKey[key], "HUD group lists shortcut " .. key)
  end
  assert(byKey["S"]:find("Search", 1, true), "S describes Search")
end)

h.finish()
