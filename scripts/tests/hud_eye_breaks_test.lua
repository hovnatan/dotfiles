-- hud.lua's eye-break Tile and pane (through real panel.lua, windowd.lua and
-- shortcuts_registry.lua) against Hammerspoon doubles: the rows' titles and
-- detail lines, the Tile's dot, and a pick dispatched through eye_breaks.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, loadMod, say, test = h.eq, h.loadMod, h.say, h.test
local GHOSTTY_APP, CHROME_APP = d.GHOSTTY_APP, d.CHROME_APP

test("eye-break rows name short or long in the title and give the length in the detail", function()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    eyeStatus = {
      title = "(+5m)",
      due = "short",
      dueTone = "red",
      shortWhen = "5m overdue",
      longWhen = "due in 30m",
      shortLength = "30s",
      longLength = "10m",
      stopped = false,
    },
  })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local rows = d.world.lastPayload.panes.eye_breaks.rows
  eq(rows[1].title, "Start due short break", "due row names short/long in title")
  eq(rows[1].detail, "30s · 5m overdue", "due row puts duration in subline")
  eq(rows[2].title, "Take a short break now", "short break row names short in title")
  eq(rows[2].detail, "30s · 5m overdue", "short break row puts duration in subline")
  eq(rows[3].title, "Take a long break now", "long break row names long in title")
  eq(rows[3].detail, "10m · due in 30m", "long break row puts duration in subline")
end)

test("a due eye break's Badge takes the tone eye_breaks names: the edge tab's for that break", function()
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  for _, tone in ipairs({ "red", "purple" }) do
    local mod = loadMod({
      frontApp = GHOSTTY_APP,
      underPid = 10,
      eyeStatus = {
        title = "+9m",
        due = tone == "purple" and "long" or "short",
        dueTone = tone,
        shortWhen = "9m overdue",
        longWhen = "9m overdue",
        shortLength = "30s",
        longLength = "10m",
        stopped = false,
      },
    })
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    local tile = d.world.lastPayload.rail[1]
    eq(tile.badge, "+9m", "the Badge is the minutes overdue")
    eq(d.world.lastPayload.panes.eye_breaks.hint, nil, "which the pane's header does not repeat")
    eq(tile.badgeTone, tone, "the Badge's tone is the due break's")
    assert(css:find(".badge." .. tone .. " {", 1, true), "hud.css lacks .badge." .. tone)
  end
end)

test("an eye break that is not due gives its Tile a neutral Badge with no left dot, as a muted mic does", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, micMuted = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local rail = d.world.lastPayload.rail
  eq(rail[1].title, "Eye break", "idle rail title is Eye break")
  eq(d.world.lastPayload.panes.eye_breaks.title, "Eye break", "pane title is Eye break")
  eq(rail[1].badgeTone, nil, "neutral Badge on idle eye breaks")
  eq(rail[2].badge, "muted", "a muted mic says so")
  eq(rail[2].badgeTone, nil, "neutral Badge on muted mic")
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, micMuted = false })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  local liveMic = d.world.lastPayload.rail[2]
  eq(liveMic.badge, "live", "a live mic says so")
  eq(liveMic.badgeTone, nil, "neutral Badge on a live mic too")
  eq(
    d.world.lastPayload.panes.eye_breaks.footer,
    "Last idle: 7m (12:05-12:12)",
    "eye_breaks pane carries the last idle line as its footer"
  )
end)

test("picking eye_breaks snooze dispatches through eye_breaks and restores front app", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "eye_breaks", id = "snooze" })
  eq(d.world.actions[1], "eye_snooze", "eye_breaks.snooze called")
  eq(d.world.activated[1], "com.google.Chrome", "the app in front is restored after snooze")
end)

h.finish()
