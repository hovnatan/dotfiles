-- hud_tinted_icons.lua, wired into hud.lua, against Hammerspoon doubles: one
-- helper run per batch of new bundles, its icons pushed to the open page once,
-- a failed or hung run alerted and retried on the next open.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, SIZES, loadMod, test = h.eq, h.SIZES, h.loadMod, h.test
local GHOSTTY_APP = d.GHOSTTY_APP

local HELPER = "/scripts/macos/tinted_icons.swift"

test("tinted icons are fetched in one batch, pushed to the open page, and not fetched or sent again", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.panes.all_windows.rows[1].tintedIcon, "tinted:com.mitchellh.ghostty", "row's tinted key")
  eq(#d.world.tasks, 1, "one helper run")
  local t = d.world.tasks[1]
  eq(t.path:sub(-#HELPER), HELPER, "runs the helper")
  eq(t.args[1], tostring(SIZES.icon), "icon size first")
  eq(#t.args, 4, "size + 3 unique bundles")

  d.world.jsonDecodeMap = {
    ["{part1}{part2}"] = {
      ["com.mitchellh.ghostty"] = "data:image/png;base64,tinted-ghostty",
      ["com.google.Chrome"] = "data:image/png;base64,tinted-chrome",
    },
  }
  eq(t.stream(t, "{part1}", ""), true, "stream callback keeps reading")
  t.callback(0, "{part2}", "")
  eq(d.world.scripts[#d.world.scripts], "setIcons(...[{}])", "pushed to the open HUD")
  local pushed = d.world.lastCallArgs[1]
  eq(pushed["tinted:com.mitchellh.ghostty"], "data:image/png;base64,tinted-ghostty", "ghostty pushed")
  eq(pushed["tinted:com.google.Chrome"], "data:image/png;base64,tinted-chrome", "chrome pushed")
  eq(pushed["tinted:com.tinyspeck.slackmacgap"], nil, "a bundle the helper had no icon for")

  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.tasks, 1, "cached bundles are not fetched again")
  eq(d.world.lastPayload.icons, nil, "pushed icons are not sent again")
end)

test("a failed helper run alerts, and its bundles are fetched again on the next open", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  d.world.tasks[1].callback(1, "", "tinted_icons: missing private class ISIcon\n")
  eq(#d.world.alerts, 1, "failure alerted")
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.tasks, 2, "fetched again")
  eq(#d.world.tasks[2].args, 4, "the whole failed batch")
end)

test("a helper run past its timeout is terminated, alerted, and fetched again on the next open", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local hung = d.world.tasks[1]
  d.world.tintedTimer.fire()
  eq(hung.terminated, true, "terminated")
  eq(#d.world.alerts, 1, "timeout alerted")
  hung.callback(15, "", "")
  eq(#d.world.alerts, 1, "its end, after the timeout, ignored")
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#d.world.tasks, 2, "fetched again")
end)
