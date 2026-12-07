-- What hud.lua makes of windowd's list beyond its rows: no window current,
-- a daemon still searching. Against Hammerspoon doubles; runs under plain
-- Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, loadMod, test = h.eq, h.loadMod, h.test
local GHOSTTY_APP = d.GHOSTTY_APP

test("with no window current no row is marked so, and each list opens on its first row", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, noCurrent = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local panes = d.world.lastPayload.panes
  for _, row in ipairs(panes.all_windows.rows) do
    eq(row.current, nil, "no row of All windows is marked current")
    eq(row.detail, "", "no row of All windows carries detail")
    for _, tag in ipairs(row.tags) do
      assert(tag.text ~= "current", "no row of All windows carries a current tag")
    end
  end
  eq(panes.all_windows.selected, 0, "All windows opens on its first row")
  eq(panes.ghostty_windows.selected, 0, "Ghostty windows too")
  eq(panes.chrome_windows.selected, 0, "Chrome windows too")
end)

test("a list from a daemon still searching says so in the pane's hint", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.panes.all_windows.hint, "4 recent", "a list that is whole")

  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, searching = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload.panes.all_windows.hint, "4 recent, still searching", "a list that may grow")
end)

test("an open overtaken by another while windowd is asked leaves the other's HUD as it is", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  d.world.duringAsk = function()
    mod.toggle("a Left Command tap")
    assert(mod.isOpen(), "the HUD the tap opened")
    d.world.lastPayload = nil
  end
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(d.world.lastPayload, nil, "nothing rendered over the HUD the tap opened")
  assert(mod.isOpen(), "that HUD is still up")
end)

h.finish()
