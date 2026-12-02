-- hud.lua (through real panel.lua, alttab.lua and shortcuts_registry.lua)
-- against Hammerspoon doubles, by mouse:
--
--   plain middle-click (any app)  --> swallow down/drag/up, open HUD on up
--   Option+middle-click (any app) --> strip alt flag, pass native middle-click
--   other modified middle-clicks  --> pass through untouched
--   rail actions / pane picks     --> dispatch cleanly, focus restore, error guard
--
-- and the page it loads, and the toast's palette. The keyboard is
-- hud_switch_test.lua's. Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, uiTheme, SIZES, SHELL_INSET, PANEL_H, ICON_DIMS, loadMod, say, test =
  h.eq, h.uiTheme, h.SIZES, h.SHELL_INSET, h.PANEL_H, h.ICON_DIMS, h.loadMod, h.say, h.test
local TYPES, makeMouseEvent, GHOSTTY_APP, CHROME_APP, SLACK_APP, VIEWER_WINDOWS =
  d.TYPES, d.makeMouseEvent, d.GHOSTTY_APP, d.CHROME_APP, d.SLACK_APP, d.VIEWER_WINDOWS

test("plain middle-click on Ghostty swallows down/drag/up and opens app_windows anchored at gap", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  assert(d.world.tapRunning, "tap started")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 800, y = 400 })), true, "down swallowed")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDragged, { x = 804, y = 402 })), true, "drag swallowed")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 804, y = 402 })), true, "up swallowed")
  assert(d.world.listTimer, "deferred open scheduled")

  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD open")
  eq(d.world.alpha, 0, "transparent until painted")
  eq(d.world.lastPayload.activePane, "app_windows", "default pane for Ghostty")
  eq(d.world.lastPayload.colors.mark, "#d79921", "Ghostty uses gruvbox palette")
  eq(d.world.lastPayload.panes.app_windows.selected, 1, "2nd window pre-selected (0-based)")
  eq(#d.world.lastPayload.panes.app_windows.rows, 2, "only Ghostty windows")
  -- Pointer lands 40 px inside the pane (past the shell, the rail and the gap)
  -- and vertically centered on row 2 (under the pane's border, header and
  -- padding), with both columns top-aligned inside the outer HUD frame.
  local anchorX = SHELL_INSET + SIZES["rail-w"] + SIZES.gap + 40
  local anchorY = SHELL_INSET + SIZES["pane-border"] + SIZES.header + SIZES["body-pad"] + 1.5 * SIZES.row
  eq(d.world.frame.x, math.floor(804 - anchorX), "anchored 40px inside pane")
  eq(d.world.frame.y, math.floor(402 - anchorY), "anchored vertically on row 2 middle")
  eq(d.world.frame.h, PANEL_H, "top-aligned panel height")

  say({ action = "painted", opening = 1 })
  eq(d.world.alpha, 1, "revealed on painted")

  -- Clicking low on the screen clamps to fullFrame (not frame, which reserves
  -- the Dock strip).
  mod.open({ x = 800, y = 1040 }, GHOSTTY_APP)
  eq(d.world.frame.y, 1080 - PANEL_H - 8, "bottom edge clamps to fullFrame minus margin")
end)

test("single-window app falls back to all_windows pane with row 2 selected", function()
  local mod = loadMod({ frontApp = SLACK_APP, underPid = 30 })
  mod.open({ x = 800, y = 400 }, SLACK_APP)
  eq(d.world.lastPayload.activePane, "all_windows", "single-window app falls back to all_windows")
  eq(d.world.lastPayload.panes.all_windows.selected, 1, "2nd overall window selected")
  eq(#d.world.lastPayload.panes.app_windows.rows, 1, "app_windows still holds Slack's 1 window")

  -- Ghostty is no exception.
  local oneGhostty = {
    { id = 101, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 0 },
    { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  }
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = oneGhostty })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.activePane, "all_windows", "Ghostty with one window opens on all_windows too")
  eq(d.world.lastPayload.colors.mark, "#d79921", "and keeps its theme")
end)

test("plain middle-click in Chrome opens HUD immediately on release", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 600, y = 300 })), true, "down swallowed in Chrome")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 600, y = 300 })), true, "up swallowed in Chrome")
  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened in Chrome")
end)

test("Chrome windows strip suffix and show prominent profile tags", function()
  local mod = loadMod({
    frontApp = CHROME_APP,
    underPid = 20,
    localConfig = { work_chrome_profile = "Profile 1", default_chrome_profile = "Default" },
    chromeLocalState = {
      profile = {
        info_cache = {
          ["Profile 1"] = { name = "alice@work.example" },
          ["Default"] = { name = "alice@personal.example" },
        },
      },
    },
    windows = {
      {
        id = 201,
        title = "Meet - standup - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 0,
      },
      {
        id = 202,
        title = "Inbox - Gmail - Google Chrome - GuestName",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 1,
      },
      {
        id = 203,
        title = "Docs - Google Chrome - Alice (alice@personal.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 2,
      },
    },
  })
  mod.open({ x = 800, y = 400 }, CHROME_APP)
  eq(d.world.lastPayload.activePane, "app_windows", "multi-window Chrome defaults to app_windows")
  eq(d.world.lastPayload.colors.mark, "#0a84ff", "non-Ghostty uses neutral palette")
  local rows = d.world.lastPayload.panes.app_windows.rows
  eq(rows[1].title, "Meet - standup", "tab title stripped of Chrome/profile suffix")
  eq(rows[1].tag.text, "Work", "work profile mapped to Work")
  eq(rows[1].tag.tone, "amber", "work profile amber tag")
  eq(rows[2].title, "Inbox - Gmail", "other profile tab title stripped")
  eq(rows[2].tag.text, "GuestName", "other profile keeps name")
  eq(rows[2].tag.tone, nil, "other profile uses neutral tag")
  eq(rows[3].title, "Docs", "personal tab title stripped")
  eq(rows[3].tag.text, "Personal", "default profile mapped to Personal")
  eq(rows[3].tag.tone, "purple", "personal profile purple tag")

  local allRows = d.world.lastPayload.panes.all_windows.rows
  eq(allRows[1].detail, "current", "All windows drops app name, marks current row")
  eq(allRows[1].tag.text, "Work", "All windows carries work profile tag")
  eq(allRows[1].tag.tone, "amber", "All windows work tag is amber")
  eq(allRows[2].detail, "", "All windows has no app-name footer on other rows")
  eq(allRows[2].tag.text, "GuestName", "All windows carries other profile tag")
  eq(allRows[2].tag.tone, nil, "All windows other profile tag is neutral")
  eq(allRows[3].detail, "", "All windows has no app-name footer on personal row")
  eq(allRows[3].tag.text, "Personal", "All windows carries personal profile tag")
  eq(allRows[3].tag.tone, "purple", "All windows personal tag is purple")
end)

test("App and All windows carry app icons cached per appearance and sent only once", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(
    d.world.lastPayload.panes.app_windows.rows[1].icon,
    "dark:com.mitchellh.ghostty",
    "App windows rows reference dark icon key"
  )
  eq(
    d.world.lastPayload.panes.all_windows.rows[1].icon,
    "dark:com.mitchellh.ghostty",
    "All windows rows reference dark icon key"
  )
  eq(
    d.world.lastPayload.panes.all_windows.rows[2].icon,
    "dark:com.google.Chrome",
    "Chrome row references dark icon key"
  )
  eq(#d.world.iconLookups, 3, "each unique bundle encoded once despite 2 Ghostty windows")
  eq(
    d.world.lastPayload.icons["dark:com.mitchellh.ghostty"],
    "data:image/png;base64,dark:com.mitchellh.ghostty:" .. ICON_DIMS,
    "dark Retina PNG at the row icon's size"
  )
  eq(
    d.world.lastPayload.icons["dark:com.google.Chrome"],
    "data:image/png;base64,dark:com.google.Chrome:" .. ICON_DIMS,
    "Chrome dark icon sent"
  )
  eq(
    d.world.lastPayload.icons["dark:com.tinyspeck.slackmacgap"],
    "data:image/png;base64,dark:com.tinyspeck.slackmacgap:" .. ICON_DIMS,
    "Slack dark icon sent"
  )

  -- Second open in the same appearance: neither re-encoded nor resent.
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.iconLookups, 3, "no new icon lookups on second open")
  eq(d.world.lastPayload.icons, nil, "already-sent icons are not resent")

  -- Switching to light mode encodes and sends light variants once, then caches both.
  d.world.interfaceStyle = false
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.panes.app_windows.rows[1].icon, "light:com.mitchellh.ghostty", "App rows switch to light key")
  eq(d.world.lastPayload.panes.all_windows.rows[1].icon, "light:com.mitchellh.ghostty", "rows switch to light key")
  eq(#d.world.iconLookups, 6, "light variants encoded once per bundle")
  eq(
    d.world.lastPayload.icons["light:com.google.Chrome"],
    "data:image/png;base64,light:com.google.Chrome:" .. ICON_DIMS,
    "Chrome light icon sent"
  )
  d.world.interfaceStyle = "Dark"
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.iconLookups, 6, "switching back to dark uses cached icons")
  eq(d.world.lastPayload.icons, nil, "dark icons stay cached on the page")

  -- A new app appears: only its icon is encoded and sent.
  d.world.windows = VIEWER_WINDOWS
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.iconLookups, 7, "only the newly seen bundle is encoded")
  eq(
    d.world.lastPayload.icons["dark:com.hovnatan.zathura.viewer"],
    "data:image/png;base64,dark:com.hovnatan.zathura.viewer:" .. ICON_DIMS,
    "new app icon sent"
  )
  eq(d.world.lastPayload.icons["dark:com.mitchellh.ghostty"], nil, "previously sent icon omitted")
end)

test("Option+middle-click strips alt and passes native middle-click through", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  local down = makeMouseEvent(TYPES.otherMouseDown, { x = 600, y = 300 }, { flags = { "alt" } })
  local drag = makeMouseEvent(TYPES.otherMouseDragged, { x = 610, y = 300 }, { flags = { "alt" } })
  local up = makeMouseEvent(TYPES.otherMouseUp, { x = 610, y = 300 }, { flags = { "alt" } })

  eq(d.world.onMouse(down), false, "down passes through")
  eq(next(down:getFlags()), nil, "alt stripped on down")
  eq(d.world.onMouse(drag), false, "drag passes through")
  eq(next(drag:getFlags()), nil, "alt stripped on drag")
  eq(d.world.onMouse(up), false, "up passes through")
  eq(next(up:getFlags()), nil, "alt stripped on up")
  assert(not mod.isOpen(), "HUD did not open")
end)

test("Cmd+middle-click passes through untouched with flags preserved", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  local down = makeMouseEvent(TYPES.otherMouseDown, { x = 500, y = 500 }, { flags = { "cmd" } })
  eq(d.world.onMouse(down), false, "Cmd+middle passes through")
  assert(down:getFlags().cmd, "cmd flag preserved")
  assert(not mod.isOpen(), "HUD did not open")
end)

test("rail actions close immediately, restore focus, and run target module", function()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    micMuted = true,
    eyeStatus = {
      title = "(+5m)",
      due = "short",
      snoozed = nil,
      shortWhen = "5m overdue",
      longWhen = "due in 30m",
      stopped = false,
    },
  })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.rail[1].actionId, "eye_break_due", "overdue break tile is first and clickable")
  eq(d.world.lastPayload.rail[2].title, "Mic: Muted", "live mic muted tile is second")
  eq(d.world.lastPayload.rail[2].dot, "off", "muted mic uses neutral dot, not red")
  eq(d.world.lastPayload.rail[2].tone, nil, "muted mic has no red border")
  eq(d.world.lastPayload.rail[6].badge, 2, "live notification count")
  local seenKeys = {}
  for _, tile in ipairs(d.world.lastPayload.rail) do
    assert(type(tile.key) == "string" and #tile.key == 1, "rail tile has single-char key: " .. tile.id)
    assert(not seenKeys[tile.key], "duplicate rail key: " .. tile.key)
    seenKeys[tile.key] = true
  end
  local quick = d.world.lastPayload.rail[1].quick
  eq(quick.action, "eye_break_due", "the eye-break tile's quick key starts the break")
  assert(not seenKeys[quick.key], "quick key " .. quick.key .. " does not collide with rail keys")

  say({ action = "run", id = "mic_mute" })
  assert(not mod.isOpen(), "closed immediately after mic toggle")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(d.world.actions[1], "mic_toggle", "mic_mute.toggle called")

  d.world.activated = {}
  d.world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "run", id = "clear_notifications" })
  assert(not mod.isOpen(), "closed after clear_notifications")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(d.world.actions[1], "clear_notif", "clear_notifications.clearAll called")

  d.world.activated = {}
  d.world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "run", id = "eye_break_due" })
  assert(not mod.isOpen(), "closed after eye_break_due")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored under the break screen")
  eq(d.world.actions[1], "eye_due", "eye_breaks.dueBreakNow called")
end)

test("picking window focuses via AltTab and restores previous app if focus fails", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "app_windows", id = "102" })
  assert(not mod.isOpen(), "closed after pick")
  eq(#d.world.activated, 0, "did not reactivate previous on success")
  assert(d.world.execs[#d.world.execs]:find("--focus=102", 1, true), "AltTab focus called")

  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, focusFail = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "app_windows", id = "102" })
  eq(d.world.activated[1], "com.mitchellh.ghostty", "restored previous app on focus failure")
  assert(#d.world.alerts == 1, "failure alerted")
end)

test("picking app and eye_breaks snooze dispatch through module APIs", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "apps", id = "chrome_personal" })
  eq(d.world.actions[1], "app:chrome_personal", "app_hotkeys.focus called")

  -- The pick brought Chrome forward.
  d.world.frontApp = CHROME_APP
  d.world.activated = {}
  d.world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "eye_breaks", id = "snooze" })
  eq(d.world.actions[1], "eye_snooze", "eye_breaks.snooze called")
  eq(d.world.activated[1], "com.google.Chrome", "the app in front is restored after snooze")
end)

test("middle-click while open closes HUD and restores focus; focus loss does not reactivate", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  assert(mod.isOpen(), "open")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 800, y = 400 })), true, "down swallowed while open")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 800, y = 400 })), true, "up swallowed while open")
  assert(not mod.isOpen(), "closed on middle-click")
  eq(d.world.activated[1], "com.mitchellh.ghostty", "previous app restored")

  d.world.activated = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  d.world.onWindow("focusChange", nil, false)
  assert(not mod.isOpen(), "closed on focus loss")
  eq(#d.world.activated, 0, "no reactivation on focus loss")
end)

test("a toast takes the HUD palette of the app in front and the appearance; its tone is the border", function()
  loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  local toast = require("toast")

  toast.show("over Ghostty", { tone = "accent" })
  eq(d.world.alertStyle.textSize, uiTheme.font.toast, "the type scale's toast font")
  eq(d.world.alertStyle.fillColor.hex, "#1d2021", "gruvbox dark fill over Ghostty")
  eq(d.world.alertStyle.strokeColor.hex, "#d79921", "gruvbox dark accent border")

  d.world.frontApp = CHROME_APP
  d.world.interfaceStyle = false
  toast.show("over Chrome", { tone = "red" })
  eq(d.world.alertStyle.fillColor.hex, "#e8e8ed", "neutral light fill over Chrome")
  eq(d.world.alertStyle.strokeColor.hex, "#d93025", "neutral light red border")

  eq(pcall(toast.show, "bogus theme", { theme = "bogus" }), false, "unknown theme raises loudly")
  eq(pcall(toast.show, "bogus tone", { tone = "bogus" }), false, "unknown tone raises loudly")
end)

test("the page reaches the webview with hud.css and hud.js put in place of their tags", function()
  loadMod()
  local page = d.world.html
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  local js = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.js")):read("a")
  eq(page:find('<link rel="stylesheet"', 1, true), nil, "no stylesheet link left")
  assert(page:find("<style>\n" .. css .. "</style>", 1, true), "hud.css is in the page whole, as a <style>")
  eq(page:find("<script src=", 1, true), nil, "no script src left")
  assert(page:find("<script>\n" .. js .. "</script>", 1, true), "hud.js is in the page whole, as a <script>")
end)

test("a stylesheet link or script src written any other way raises, naming it", function()
  local dir = os.tmpname()
  os.remove(dir)
  assert(os.execute("mkdir " .. dir))
  local src = arg[1] .. "/home/.hammerspoon/"
  local html = assert(io.open(src .. "hud.html")):read("a")
  local other, n = html:gsub('<link rel="stylesheet" href="hud.css" />', '<link href="hud.css" rel="stylesheet">')
  eq(n, 1, "hud.html links hud.css once, as panel.lua expects")
  assert(io.open(dir .. "/hud.html", "w")):write(other):close()
  assert(os.execute("cp " .. src .. "hud.css " .. src .. "hud.js " .. dir))
  local ok, err = pcall(loadMod, { configdir = dir })
  eq(ok, false, "the page loads no stylesheet, so the load raises")
  assert(
    tostring(err):find('<link href="hud.css" rel="stylesheet">', 1, true),
    "the error names the link: " .. tostring(err)
  )

  local otherScript, sn = html:gsub('<script src="hud.js"></script>', '<script defer src="hud.js"></script>')
  eq(sn, 1, "hud.html loads hud.js once, as panel.lua expects")
  assert(io.open(dir .. "/hud.html", "w")):write(otherScript):close()
  ok, err = pcall(loadMod, { configdir = dir })
  os.execute("rm -r " .. dir)
  eq(ok, false, "the page loads no script, so the load raises")
  assert(tostring(err):find('<script defer src="hud.js">', 1, true), "the error names the script: " .. tostring(err))
end)

h.finish()
