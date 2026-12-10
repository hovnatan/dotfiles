package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, SIZES, loadMod, test = h.eq, h.SIZES, h.loadMod, h.test
local GHOSTTY_APP = d.GHOSTTY_APP

local HELPER = "/scripts/macos/app_icons.swift"

test(
  "native app icons (light, dark) are fetched in one batch, pushed to the open page, and cached across appearance switches",
  function()
    local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    eq(d.world.lastPayload.panes.all_windows.rows[1].icon, "dark:com.mitchellh.ghostty", "row's dark icon key")
    eq(
      d.world.lastPayload.panes.all_windows.rows[1].fallbackIcon,
      "fallback:com.mitchellh.ghostty",
      "row's fallback key"
    )
    eq(#d.world.tasks, 1, "one helper run")
    local t = d.world.tasks[1]
    eq(t.path:sub(-#HELPER), HELPER, "runs the helper")
    eq(t.args[1], tostring(SIZES.icon), "icon size first")
    eq(#t.args, 4, "size + 3 unique bundles")

    d.world.jsonDecodeMap = {
      ["{icons}"] = {
        ["light:com.mitchellh.ghostty"] = "data:image/png;base64,is-light-ghostty",
        ["dark:com.mitchellh.ghostty"] = "data:image/png;base64,is-dark-ghostty",
        ["light:com.google.Chrome"] = "data:image/png;base64,is-light-chrome",
        ["dark:com.google.Chrome"] = "data:image/png;base64,is-dark-chrome",
      },
    }
    t.finish(0, "{icons}", "")
    eq(d.world.scripts[#d.world.scripts], "setIcons(...[{}])", "pushed to the open HUD")
    local pushed = d.world.lastCallArgs[1]
    eq(pushed["light:com.google.Chrome"], "data:image/png;base64,is-light-chrome", "chrome light pushed")
    eq(pushed["dark:com.google.Chrome"], "data:image/png;base64,is-dark-chrome", "chrome dark pushed")
    eq(pushed["dark:com.tinyspeck.slackmacgap"], nil, "a bundle the helper had no icon for")

    local lookupsBeforeSwitch = #d.world.iconLookups
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    eq(#d.world.tasks, 1, "cached bundles are not fetched again")
    eq(d.world.lastPayload.icons, nil, "pushed icons are not sent again")

    -- Switching appearance uses the already-rendered IconServices variant without re-calling hs.image.
    d.world.interfaceStyle = false
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    eq(#d.world.tasks, 1, "no new helper run on appearance switch")
    eq(#d.world.iconLookups, lookupsBeforeSwitch, "no hs.image lookup on appearance switch")
    eq(d.world.lastPayload.icons, nil, "all native and fallback icons are already on the page")
    eq(
      d.world.lastPayload.panes.chrome_windows.rows[1].icon,
      "light:com.google.Chrome",
      "rows reference light key in light mode"
    )
    eq(
      d.world.lastPayload.panes.chrome_windows.rows[1].fallbackIcon,
      "fallback:com.google.Chrome",
      "rows keep fallback key"
    )
  end
)

test("each Tile carries an icon: its app's own, or an SF Symbol drawn once to fit the Tile", function()
  local uiTheme = require("ui_theme")
  -- No Chrome window: its Tile is pinned all the same, and wants its icon.
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    micMuted = true,
    windows = {
      { id = 101, title = "a", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 0 },
    },
  })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local payload = d.world.lastPayload
  local symbols, apps = {}, {}
  for _, tile in ipairs(payload.rail) do
    symbols[tile.id], apps[tile.id] = tile.symbol, tile.icon
  end
  eq(symbols.eye_breaks, "symbol:eye", "eye break")
  eq(symbols.mic_mute, "symbol:mic.slash", "a muted mic is struck through")
  eq(symbols.all_windows, "symbol:macwindow.on.rectangle", "all windows")
  eq(symbols.clear_notifications, "symbol:bell", "notifications")
  eq(symbols.shortcuts, "symbol:keyboard", "shortcuts")
  eq(apps.ghostty_windows, "dark:com.mitchellh.ghostty", "an app's Tile carries the app's icon")
  eq(symbols.ghostty_windows, "symbol:macwindow", "and a symbol for an app with no icon")
  eq(apps.eye_breaks, nil, "no app icon elsewhere")
  for _, tile in ipairs(payload.rail) do
    assert(payload.icons[tile.symbol], "the page is sent " .. tostring(tile.symbol))
  end
  eq(
    payload.icons["symbol:eye"],
    string.format("data:image/png;base64,symbol:eye:%s:%s", uiTheme.hud.symbolPt, SIZES["tile-icon"]),
    "drawn at the theme's point size in the Tile's icon box"
  )
  eq(
    payload.icons["fallback:com.google.Chrome"],
    "data:image/png;base64,dark:com.google.Chrome:44x44",
    "a pinned app with no window has its icon sent"
  )
  eq(#d.world.tasks[1].args, 3, "and fetched: size + Ghostty + Chrome")

  d.world.micMuted = false
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.rail[2].symbol, "symbol:mic", "a live mic")
  eq(d.world.lastPayload.icons, nil, "symbols are sent once")
end)

test("icons rendered while the HUD is closed replace fallback icons on the next open", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  d.world.interfaceStyle = false
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  mod.close("done")

  d.world.jsonDecodeMap = {
    ["{icons}"] = {
      ["light:com.google.Chrome"] = "data:image/png;base64,is-light-chrome",
      ["dark:com.google.Chrome"] = "data:image/png;base64,is-dark-chrome",
    },
  }
  d.world.tasks[1].finish(0, "{icons}", "")

  -- Switch to dark mode and reopen: the true dark IconServices icon is sent, not a stale hs.image lookup.
  local lookupsBefore = #d.world.iconLookups
  d.world.interfaceStyle = "Dark"
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.iconLookups, lookupsBefore, "does not call hs.image for IconServices-rendered bundles")
  eq(
    d.world.lastPayload.icons["dark:com.google.Chrome"],
    "data:image/png;base64,is-dark-chrome",
    "dark Chrome icon sent"
  )
end)

test("a failed helper run alerts, and its bundles are fetched again on the next open", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  d.world.tasks[1].finish(1, "", "app_icons: missing private class ISIcon\n")
  eq(#d.world.alerts, 1, "failure alerted")
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.tasks, 2, "fetched again")
  eq(#d.world.tasks[2].args, 4, "the whole failed batch")
end)

test("a helper run past its timeout is terminated, alerted, and fetched again on the next open", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local hung = d.world.tasks[1]
  hung.timeOut()
  eq(hung.terminated, true, "terminated")
  eq(#d.world.alerts, 1, "timeout alerted")
  hung.finish(15, "", "")
  eq(#d.world.alerts, 1, "its end, after the timeout, ignored")
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.tasks, 2, "fetched again")
end)

h.finish()
