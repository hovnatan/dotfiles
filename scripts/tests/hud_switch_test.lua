-- hud.lua and cmd_switcher.lua (through real panel.lua, windowd.lua and
-- shortcuts_registry.lua) against Hammerspoon doubles, from the keyboard:
--
--   Left Command tapped alone     --> HUD centered, or closed
--   Cmd+Tab / Cmd+`               --> a flick focuses with no HUD; held, the
--                                     HUD, whose page is told the steps and
--                                     the release
--
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, PANEL_W, PANEL_H, loadMod, say, holdSwitch, releaseOn, test =
  h.eq, h.PANEL_W, h.PANEL_H, h.loadMod, h.say, h.holdSwitch, h.releaseOn, h.test
local TYPES, makeMouseEvent, makeKeyEvent, KEYCODES, cmdDown, cmdUp, press, HAMMERSPOON_APP, GHOSTTY_APP, SLACK_APP, DEFAULT_WINDOWS, ZATHURA_APP, viewerWindow, VIEWER_WINDOWS =
  d.TYPES,
  d.makeMouseEvent,
  d.makeKeyEvent,
  d.KEYCODES,
  d.cmdDown,
  d.cmdUp,
  d.press,
  d.HAMMERSPOON_APP,
  d.GHOSTTY_APP,
  d.SLACK_APP,
  d.DEFAULT_WINDOWS,
  d.ZATHURA_APP,
  d.viewerWindow,
  d.VIEWER_WINDOWS

test("single Left Command tap toggles HUD centered immediately on release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  assert(d.world.keyTapRunning, "keyTap started")

  eq(cmdDown(), false, "down never swallowed")
  d.world.now = d.world.now + 0.08
  eq(cmdUp(), false, "up never swallowed")
  assert(d.world.listTimer, "deferred open scheduled on release")

  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened after single Left Cmd tap")
  eq(d.world.frame.x, math.floor((1920 - PANEL_W) / 2), "horizontally centered")
  eq(d.world.frame.y, math.floor((1080 - PANEL_H) / 2), "vertically centered")

  -- A second single tap toggles it closed and restores focus.
  d.world.listTimer = nil
  d.world.now = d.world.now + 1.0
  cmdDown()
  d.world.now = d.world.now + 0.06
  cmdUp()
  d.world.listTimer.fire()
  assert(not mod.isOpen(), "closed on second single Left Cmd tap")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")
end)

test("Left Command chords, long holds, and Right Command do not open HUD", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  -- Left Cmd + C
  cmdDown()
  press("c")
  d.world.now = d.world.now + 0.08
  cmdUp()
  eq(d.world.listTimer, nil, "chord does not open HUD")

  -- Left Cmd + click
  cmdDown()
  d.world.onCmd(makeKeyEvent(TYPES.leftMouseDown, 0, { "cmd" }))
  d.world.now = d.world.now + 0.08
  cmdUp()
  eq(d.world.listTimer, nil, "cmd+click does not open HUD")

  -- Long hold (> 0.30s)
  cmdDown()
  d.world.now = d.world.now + 0.40
  cmdUp()
  eq(d.world.listTimer, nil, "long hold does not open HUD")

  -- Right Cmd (54) ignored (free for Superwhisper)
  d.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.rightcmd, { "cmd" }))
  d.world.now = d.world.now + 0.06
  d.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.rightcmd, {}))
  eq(d.world.listTimer, nil, "right Cmd does not open HUD")
  assert(not mod.isOpen(), "HUD never opened")
end)

test("Cmd+Tab held shows All windows after the delay; the page gets the steps and the release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  -- DEFAULT_WINDOWS sorted by lastFocusOrder: 101 (0), 201 (1), 102 (2), 301 (3)
  eq(cmdDown(), false, "cmd down passes")
  eq(press("tab"), true, "Cmd+Tab swallowed")
  d.world.listTimer.fire()
  assert(not mod.isOpen(), "no HUD before the delay")
  eq(d.world.lastPayload, nil, "nothing rendered before the delay")
  -- A step before the HUD shows moves the row it opens on.
  eq(press("tab"), true, "2nd Tab swallowed")
  eq(#d.world.scripts, 0, "no page to tell yet")
  d.world.showTimer.fire()
  assert(mod.isOpen(), "HUD opened")
  eq(d.world.lastPayload.activePane, "all_windows", "Cmd+Tab opens all_windows")
  eq(d.world.lastPayload.switchMode, "⌘⇥", "Cmd+Tab sets switchMode indicator")
  eq(d.world.lastPayload.panes.all_windows.selected, 2, "on the 3rd window (id 102), two steps on")

  eq(press("tab"), true, "3rd Tab swallowed")
  eq(d.world.scripts[#d.world.scripts], "moveSelection(...[1])", "a step on goes to the page")
  -- Pressing Shift alone while Cmd is held steps back, as in macOS's own switcher.
  eq(d.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.shift, { "cmd", "shift" })), false, "Shift down passes")
  eq(d.world.scripts[#d.world.scripts], "moveSelection(...[-1])", "Shift down steps back")
  eq(d.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.shift, { "cmd" })), false, "Shift up passes")
  local scriptCount = #d.world.scripts
  eq(d.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.shift, { "cmd" })), false, "redundant Shift up is a no-op")
  eq(#d.world.scripts, scriptCount, "Shift up does not step")
  eq(press("tab", { "cmd", "shift" }), true, "Tab with Shift still steps forward (no double-back)")
  eq(d.world.scripts[#d.world.scripts], "moveSelection(...[1])", "Tab steps forward")
  eq(press("down"), true, "Down swallowed")
  eq(d.world.scripts[#d.world.scripts], "moveSelection(...[1])", "Down steps on")

  releaseOn("all_windows", "301")
  assert(not mod.isOpen(), "HUD closed on Cmd release")
  assert(d.world.asked[#d.world.asked] == "focus 301", "focused what the page had selected")
  eq(press("down", {}), false, "Down passes through once the switch is over")
end)

test("Cmd+Tab with the HUD already up turns it to the switch at once", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 700, y = 400 }))
  d.world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 700, y = 400 }))
  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened by the click")
  eq(d.world.lastPayload.switchMode, nil, "not a switch yet")

  d.world.showTimer = nil
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  d.world.listTimer.fire()
  eq(d.world.showTimer, nil, "no delay for a HUD that is up")
  eq(d.world.lastPayload.activePane, "all_windows", "turned to all_windows")
  eq(d.world.lastPayload.switchMode, "⌘⇥", "as a switch")
  releaseOn("all_windows", "201")
  assert(d.world.asked[#d.world.asked] == "focus 201", "focused what the page had selected")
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
  eq(d.world.lastPayload.rail[5].title, "Zathura", "contextual tile is titled after the app the HUD is up over")
  eq(d.world.lastPayload.rail[5].sub, nil, "contextual tile carries no filler sub")
  eq(#d.world.lastPayload.panes.app_windows.rows, 3, "its windows")
  eq(d.world.lastPayload.panes.app_windows.selected, 1, "on the one before")
  releaseOn("app_windows", "501")
  assert(d.world.asked[#d.world.asked] == "focus 501", "and brings that one forward")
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

test("a Cmd+Tab flick focuses directly, with no HUD", function()
  -- Cmd up before the list has come.
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  eq(cmdUp(), false, "cmd up")
  d.world.listTimer.fire()
  eq(d.world.showTimer, nil, "no HUD scheduled")
  assert(d.world.asked[#d.world.asked] == "focus 201", "focused 2nd window (201) directly")

  -- Cmd up after the list, within the delay; two steps on.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  press("tab")
  d.world.listTimer.fire()
  press("tab")
  cmdUp()
  eq(d.world.showTimer.stopped, true, "the HUD is called off")
  d.world.listTimer.fire()
  assert(d.world.asked[#d.world.asked] == "focus 102", "focused 3rd window (102) directly")
  assert(not mod.isOpen(), "HUD never opened")
  eq(d.world.lastPayload, nil, "nothing was rendered")
end)

test("Cmd+Tab then Esc cancels switch and restores focus without switching on Cmd release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  assert(mod.isOpen(), "HUD open")

  local askedBefore = #d.world.asked
  eq(press("escape"), true, "Esc swallowed")
  assert(not mod.isOpen(), "HUD closed on Esc")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")

  d.world.listTimer = nil
  cmdUp()
  eq(d.world.listTimer, nil, "Cmd release after Esc does not commit")
  eq(#d.world.asked, askedBefore, "windowd was not asked")

  -- Esc within the delay: no HUD comes.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  press("tab")
  d.world.listTimer.fire()
  eq(press("escape"), true, "Esc swallowed before the HUD shows")
  eq(d.world.showTimer.stopped, true, "the HUD is called off")
  eq(press("down", {}), false, "Down passes through after the cancel")
end)

test("Esc while the list is on its way ends the switch: no HUD comes", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  d.world.duringAsk = function()
    eq(press("escape"), true, "Esc swallowed while the list is asked for")
  end
  d.world.listTimer.fire()
  eq(d.world.showTimer, nil, "no HUD scheduled for a switch that is over")
  assert(not mod.isOpen(), "no HUD")
  eq(press("down", {}), false, "Down passes through after the cancel")
end)

test("with no window current a flick goes to the first row, and back from it to the last", function()
  loadMod({ frontApp = GHOSTTY_APP, underPid = 10, noCurrent = true })
  cmdDown()
  press("tab")
  cmdUp()
  d.world.listTimer.fire()
  eq(d.world.asked[#d.world.asked], "focus 101", "the most recent window")

  loadMod({ frontApp = GHOSTTY_APP, underPid = 10, noCurrent = true })
  cmdDown()
  press("tab", { "cmd", "shift" })
  cmdUp()
  d.world.listTimer.fire()
  eq(d.world.asked[#d.world.asked], "focus 301", "the least recent window")
end)

test("a window list that fails ends the switch: later keys pass through", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, listFail = true })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  d.world.listTimer.fire()
  eq(#d.world.alerts, 1, "the failed list is alerted")
  assert(not mod.isOpen(), "no HUD without a list")
  cmdUp()
  eq(press("down", {}), false, "Down passes through once the switch has failed")
  eq(press("escape", {}), false, "Esc passes through too")
end)

test("Cmd+` opens Ghostty, Chrome, or contextual app_windows over a 1-window 3rd app", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "Cmd+` over Ghostty opens ghostty_windows")
  eq(d.world.lastPayload.switchMode, "⌘`", "Cmd+` sets switchMode indicator")
  eq(d.world.lastPayload.panes.ghostty_windows.selected, 1, "2nd Ghostty window (id 102) selected")
  releaseOn("ghostty_windows", "102")
  assert(d.world.asked[#d.world.asked] == "focus 102", "focused 2nd Ghostty window")

  local twoChromes = {
    { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 0 },
    { id = 202, title = "Mail", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  }
  mod = loadMod({ frontApp = d.CHROME_APP, underPid = 20, windows = twoChromes })
  holdSwitch("`")
  eq(d.world.lastPayload.activePane, "chrome_windows", "Cmd+` over Chrome opens chrome_windows")
  eq(d.world.lastPayload.panes.chrome_windows.selected, 1, "2nd Chrome window (id 202) selected")
  releaseOn("chrome_windows", "202")
  assert(d.world.asked[#d.world.asked] == "focus 202", "focused 2nd Chrome window")

  -- Holding Cmd+` over a single-window 3rd app forces the contextual app_windows pane.
  mod = loadMod({ frontApp = SLACK_APP, underPid = 30 })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open over 1-window Slack")
  eq(d.world.lastPayload.activePane, "app_windows", "opens contextual app_windows")
  eq(#d.world.lastPayload.panes.app_windows.rows, 1, "holds Slack's 1 window")
  releaseOn("app_windows", "301")
  assert(d.world.asked[#d.world.asked] == "focus 301", "focused Slack window")
end)

test("Cmd+` over a Zathura viewer switches among the viewers like any app's windows", function()
  -- A flick: the viewer in front before this one.
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  d.world.listTimer.fire()
  cmdUp()
  d.world.listTimer.fire()
  assert(d.world.asked[#d.world.asked] == "focus 501", "focused the viewer before this one")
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
  assert(d.world.asked[#d.world.asked] == "focus 502", "focused the viewer the page had selected")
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

test("Cmd release brings forward a window, and nothing else", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  releaseOn("chrome_windows", "201")
  assert(not mod.isOpen(), "closed on a Chrome window row")
  assert(d.world.asked[#d.world.asked] == "focus 201", "the Chrome window comes forward")

  -- No row selected (e.g. an empty pane): closed, focus given back.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  local askedBefore = #d.world.asked
  releaseOn(nil, nil)
  assert(not mod.isOpen(), "closed with nothing selected")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(#d.world.asked, askedBefore, "windowd was not asked")

  -- An eye-break choice is not run by letting go of a key.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  releaseOn("eye_breaks", "snooze")
  assert(not mod.isOpen(), "closed on an eye-break row")
  eq(#d.world.actions, 0, "the choice was not run")
end)

test("a pick by mouse ends the switch while Cmd is still down", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  say({ action = "pick", pane = "all_windows", id = "301" })
  assert(not mod.isOpen(), "closed on the pick")
  assert(d.world.asked[#d.world.asked] == "focus 301", "focused the picked window")

  eq(press("down"), false, "Down passes through: the switch is over")
  local scripts = #d.world.scripts
  d.world.listTimer = nil
  cmdUp()
  eq(d.world.listTimer, nil, "Cmd release commits nothing")
  eq(#d.world.scripts, scripts, "the page is not asked")
end)

test("Cmd release while render() is still in flight cancels the HUD and focuses directly", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, deferRender = true })
  holdSwitch()
  assert(not mod.isOpen(), "render() is still in flight so HUD is not open yet")
  assert(d.world.finishRender, "render callback queued")

  -- Another Tab during the render window still updates the target window.
  eq(press("tab"), true, "Tab during render swallowed")
  eq(cmdUp(), false, "cmd up")
  d.world.listTimer.fire()
  assert(d.world.asked[#d.world.asked] == "focus 102", "focused 3rd window (102) directly")
  assert(not mod.isOpen(), "HUD stays closed")

  -- When the in-flight render() callback finally arrives, it is dropped.
  d.world.finishRender()
  assert(not mod.isOpen(), "late render() does not leave HUD stuck open")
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

test("a flick with the HUD open whose window does not come forward gives the keyboard back", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, focusFail = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)

  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  cmdUp()
  d.world.listTimer.fire()
  assert(not mod.isOpen(), "HUD closed")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(#d.world.alerts, 1, "failure alerted")
end)

test("a reload with the HUD up gives the keyboard back", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  _G.hs.shutdownCallback()
  assert(not mod.isOpen(), "closed")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(d.world.deleted, 1, "webview deleted")
end)

test("AX lookup error passes middle-click through safely and shutdown cleans up", function()
  local prevCalled = false
  loadMod({
    axError = "timed out",
    prevShutdown = function()
      prevCalled = true
    end,
  })
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 500, y = 500 })), false, "passes through on AX error")

  _G.hs.shutdownCallback()
  eq(d.world.tapRunning, false, "tap stopped on shutdown")
  eq(d.world.keyTapRunning, false, "keyTap stopped on shutdown")
  eq(d.world.deleted, 1, "webview deleted on shutdown")
  assert(prevCalled, "previous shutdownCallback chained")
end)

h.finish()
