package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, SIZES, loadMod, test = h.eq, h.SIZES, h.loadMod, h.test
local GHOSTTY_APP = d.GHOSTTY_APP

local HELPER = "/scripts/macos/app_icons.swift"

test(
  "app icons (light, dark, tinted-light, tinted-dark) are fetched in one batch, pushed to the open page, and cached across appearance switches",
  function()
    local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    eq(
      d.world.lastPayload.panes.all_windows.rows[1].tintedIcon,
      "tinted-dark:com.mitchellh.ghostty",
      "row's dark tinted key"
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
        ["tinted-light:com.mitchellh.ghostty"] = "data:image/png;base64,is-tinted-light-ghostty",
        ["tinted-dark:com.mitchellh.ghostty"] = "data:image/png;base64,is-tinted-dark-ghostty",
        ["light:com.google.Chrome"] = "data:image/png;base64,is-light-chrome",
        ["dark:com.google.Chrome"] = "data:image/png;base64,is-dark-chrome",
        ["tinted-light:com.google.Chrome"] = "data:image/png;base64,is-tinted-light-chrome",
        ["tinted-dark:com.google.Chrome"] = "data:image/png;base64,is-tinted-dark-chrome",
      },
    }
    t.finish(0, "{icons}", "")
    eq(d.world.scripts[#d.world.scripts], "setIcons(...[{}])", "pushed to the open HUD")
    local pushed = d.world.lastCallArgs[1]
    eq(pushed["light:com.google.Chrome"], "data:image/png;base64,is-light-chrome", "chrome light pushed")
    eq(pushed["dark:com.google.Chrome"], "data:image/png;base64,is-dark-chrome", "chrome dark pushed")
    eq(
      pushed["tinted-light:com.google.Chrome"],
      "data:image/png;base64,is-tinted-light-chrome",
      "chrome tinted-light pushed"
    )
    eq(
      pushed["tinted-dark:com.google.Chrome"],
      "data:image/png;base64,is-tinted-dark-chrome",
      "chrome tinted-dark pushed"
    )
    eq(pushed["tinted-dark:com.tinyspeck.slackmacgap"], nil, "a bundle the helper had no icon for")

    local lookupsBeforeSwitch = #d.world.iconLookups
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    eq(#d.world.tasks, 1, "cached bundles are not fetched again")
    eq(d.world.lastPayload.icons, nil, "pushed icons are not sent again")

    -- Switching appearance uses the already-rendered IconServices variant without re-calling hs.image.
    d.world.interfaceStyle = false
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    eq(#d.world.tasks, 1, "no new helper run on appearance switch")
    eq(#d.world.iconLookups, lookupsBeforeSwitch, "no hs.image lookup on appearance switch")
    eq(d.world.lastPayload.icons["light:com.google.Chrome"], nil, "Chrome light variant was already pushed")
    eq(d.world.lastPayload.icons["light:com.mitchellh.ghostty"], nil, "Ghostty light variant was already pushed")
    eq(
      d.world.lastPayload.icons["tinted-light:com.google.Chrome"],
      nil,
      "Chrome tinted-light variant was already pushed"
    )
    assert(
      d.world.lastPayload.icons["light:com.tinyspeck.slackmacgap"],
      "missing helper bundle falls back under light key"
    )
    eq(
      d.world.lastPayload.icons["tinted-light:com.tinyspeck.slackmacgap"],
      nil,
      "missing helper bundle does not fall back under tinted key"
    )
    eq(d.world.lastPayload.panes.chrome_windows.rows[1].icon, "light:com.google.Chrome", "rows reference light key")
    eq(
      d.world.lastPayload.panes.chrome_windows.rows[1].tintedIcon,
      "tinted-light:com.google.Chrome",
      "rows reference tinted-light key in light mode"
    )
  end
)

test("icons rendered while the HUD is closed replace fallback icons on the next open", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  d.world.interfaceStyle = false
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  mod.close("done")

  d.world.jsonDecodeMap = {
    ["{icons}"] = {
      ["light:com.google.Chrome"] = "data:image/png;base64,is-light-chrome",
      ["dark:com.google.Chrome"] = "data:image/png;base64,is-dark-chrome",
      ["tinted-light:com.google.Chrome"] = "data:image/png;base64,is-tinted-light-chrome",
      ["tinted-dark:com.google.Chrome"] = "data:image/png;base64,is-tinted-dark-chrome",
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
    "true dark Chrome icon sent"
  )
  eq(
    d.world.lastPayload.icons["tinted-dark:com.google.Chrome"],
    "data:image/png;base64,is-tinted-dark-chrome",
    "dark tinted Chrome icon sent"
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
