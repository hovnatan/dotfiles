-- hud.lua (through real panel.lua, windowd.lua and shortcuts_registry.lua)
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

local function assertRailKeysUnique(rail)
  local seen = {}
  for _, tile in ipairs(rail) do
    assert(type(tile.key) == "string" and #tile.key == 1, "rail tile has single-char key: " .. tile.id)
    assert(not seen[tile.key], "duplicate rail key: " .. tile.key)
    seen[tile.key] = true
  end
  local quick = rail[1].quick
  assert(not seen[quick.key], "quick key " .. quick.key .. " does not collide with rail keys")
end

test("plain middle-click on Ghostty swallows down/drag/up and opens ghostty_windows anchored at gap", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  assert(d.world.tapRunning, "tap started")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 800, y = 400 })), true, "down swallowed")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDragged, { x = 804, y = 402 })), true, "drag swallowed")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 804, y = 402 })), true, "up swallowed")
  assert(d.world.listTimer, "deferred open scheduled")

  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD open")
  eq(d.world.alpha, 0, "transparent until painted")
  eq(d.world.lastPayload.activePane, "ghostty_windows", "default pane for Ghostty")
  eq(d.world.lastPayload.colors.mark, uiTheme.palette("neutral", "dark").mark, "the neutral palette over Ghostty too")
  eq(d.world.lastPayload.panes.ghostty_windows.selected, 1, "2nd Ghostty window pre-selected (0-based)")
  eq(#d.world.lastPayload.panes.ghostty_windows.rows, 2, "only Ghostty windows")
  eq(d.world.lastPayload.panes.chrome_windows.selected, 0, "non-front Chrome opens on its most recent window")
  eq(#d.world.lastPayload.panes.chrome_windows.rows, 1, "only Chrome windows")
  eq(d.world.lastPayload.panes.app_windows, nil, "no contextual app_windows pane over Ghostty")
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
  eq(d.world.lastPayload.panes.app_windows, nil, "single-window 3rd app adds no contextual tile")

  -- Ghostty is no exception.
  local oneGhostty = {
    { id = 101, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 0 },
    { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  }
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = oneGhostty })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.activePane, "all_windows", "Ghostty with one window opens on all_windows too")
  eq(#d.world.lastPayload.panes.ghostty_windows.rows, 1, "ghostty_windows still holds its 1 window")

  -- No windows at all: falls back to all_windows (empty list).
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = {} })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.activePane, "all_windows", "empty window list opens on all_windows")
end)

test("multi-window 3rd app adds a contextual tile below Chrome and opens on it", function()
  local mod = loadMod({ frontApp = d.ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  mod.open({ x = 800, y = 400 }, d.ZATHURA_APP)
  local rail = d.world.lastPayload.rail
  eq(d.world.lastPayload.activePane, "app_windows", "defaults to contextual app_windows")
  eq(rail[3].id, "ghostty_windows", "Ghostty stays at slot 3")
  eq(rail[4].id, "chrome_windows", "Chrome stays at slot 4")
  eq(rail[5].id, "app_windows", "contextual tile sits below Chrome")
  eq(rail[5].title, "Zathura", "contextual tile is titled after the app")
  eq(rail[5].key, "w", "contextual tile takes w")
  eq(rail[5].badge, 3, "contextual tile counts the app's windows")
  eq(rail[6].id, "all_windows", "All windows follows")
  assertRailKeysUnique(rail)
end)

test("plain middle-click in Chrome opens HUD immediately on release", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 600, y = 300 })), true, "down swallowed in Chrome")
  eq(d.world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 600, y = 300 })), true, "up swallowed in Chrome")
  d.world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened in Chrome")
end)

test("Window panes carry app icons cached per appearance and sent only once", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(
    d.world.lastPayload.panes.ghostty_windows.rows[1].icon,
    "dark:com.mitchellh.ghostty",
    "Ghostty windows rows reference dark icon key"
  )
  eq(
    d.world.lastPayload.panes.chrome_windows.rows[1].icon,
    "dark:com.google.Chrome",
    "Chrome windows rows reference dark icon key"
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
  eq(
    d.world.lastPayload.panes.ghostty_windows.rows[1].icon,
    "light:com.mitchellh.ghostty",
    "Ghostty rows switch to light key"
  )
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
  eq(d.world.lastPayload.rail[1].pane, "eye_breaks", "overdue break tile is first")
  local eyePane = d.world.lastPayload.panes.eye_breaks
  eq(eyePane.rows[eyePane.selected + 1].id, "due", "clicking the tile starts the due break: its row is selected")
  eq(d.world.lastPayload.rail[2].title, "Mic: Muted", "live mic muted tile is second")
  eq(d.world.lastPayload.rail[2].dot, "off", "muted mic uses neutral dot, not red")
  eq(d.world.lastPayload.rail[6].badge, 2, "live notification count")
  eq(d.world.lastPayload.rail[6].key, "n", "Clear notifications uses n (freeing c for Chrome)")
  eq(d.world.lastPayload.rail[1].quick.action, "eye_break_due", "the eye-break tile's quick key starts the break")
  assertRailKeysUnique(d.world.lastPayload.rail)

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

test("an eye break that is not due gives its Tile the neutral dot, as a muted mic does", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, micMuted = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local rail = d.world.lastPayload.rail
  eq(rail[1].title, "Eye breaks", "no break due")
  eq(rail[1].dot, "off", "neutral dot")
  eq(rail[1].dot, rail[2].dot, "the same dot as the muted mic")
  eq(rail[1].badgeTone, nil, "and a neutral Badge")
  eq(
    d.world.lastPayload.panes.eye_breaks.footer,
    "Last idle: 7m (12:05-12:12)",
    "eye_breaks pane carries the last idle line as its footer"
  )
end)

test("a Tile with nothing to count carries no Badge", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, banners = {}, windows = {} })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.rail[6].badge, nil, "no banners: no count on the Tile")
  eq(d.world.lastPayload.rail[6].sub, "None on screen", "its second line says so")
  eq(d.world.lastPayload.rail[3].badge, nil, "no Ghostty windows: no count")
  eq(d.world.lastPayload.rail[4].badge, nil, "no Chrome windows: no count")
  eq(d.world.lastPayload.rail[5].badge, nil, "no windows at all: no count")
end)

test("picking window focuses via windowd and restores previous app if focus fails", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "ghostty_windows", id = "102" })
  assert(not mod.isOpen(), "closed after pick")
  eq(#d.world.activated, 0, "did not reactivate previous on success")
  assert(d.world.asked[#d.world.asked] == "focus 102", "windowd asked to focus")

  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "chrome_windows", id = "201" })
  assert(not mod.isOpen(), "closed after Chrome pick")
  assert(d.world.asked[#d.world.asked] == "focus 201", "windowd asked to focus Chrome window")

  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, focusFail = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "ghostty_windows", id = "102" })
  eq(d.world.activated[1], "com.mitchellh.ghostty", "restored previous app on focus failure")
  assert(#d.world.alerts == 1, "failure alerted")
end)

test("picking eye_breaks snooze dispatches through eye_breaks and restores front app", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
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

test("a toast takes the HUD palette for the appearance; its tone is the border", function()
  loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  local toast = require("toast")

  toast.show("over Ghostty", { tone = "accent" })
  eq(d.world.alertStyle.textSize, uiTheme.font.toast, "the type scale's toast font")
  local dark = uiTheme.palette("neutral", "dark")
  eq(d.world.alertStyle.fillColor.hex, dark["shell-bg"], "neutral dark fill over Ghostty")
  eq(d.world.alertStyle.strokeColor.hex, dark.mark, "neutral dark accent border")

  d.world.frontApp = CHROME_APP
  d.world.interfaceStyle = false
  toast.show("over Chrome", { tone = "red" })
  local light = uiTheme.palette("neutral", "light")
  eq(d.world.alertStyle.fillColor.hex, light["shell-bg"], "neutral light fill over Chrome")
  eq(d.world.alertStyle.strokeColor.hex, light.red, "neutral light red border")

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
