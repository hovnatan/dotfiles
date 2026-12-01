-- What of the eye-break state outlives a reload (eye_breaks_saved.lua), on a
-- made-up clock: the clocks kept, a long gap taken as rest, a write skipped
-- when only the time moved, and a saved table that does not fit raising; and
-- core.fmt.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("eye_breaks_harness")
local core, view, cfg, at, check, eq, raises, begin, start, restore, reloaded, tick, work, expect, note =
  h.core,
  h.view,
  h.cfg,
  h.at,
  h.check,
  h.eq,
  h.raises,
  h.begin,
  h.start,
  h.restore,
  h.reloaded,
  h.tick,
  h.work,
  h.expect,
  h.note

-- --- saved state: a reload keeps the clocks, a long gap is rest --------------
local s = start("save and restore")
work(s, at(0), at(12))
core.setEdgeTab(s, false)
local saved = core.saved(s)
check(saved.cfg == nil and saved.awaySince == nil, "saved holds only the persisted fields")
eq(saved.lastLongRestAt, at(0), "the long clock is saved")
local v = reloaded(s, at(12, 2))
eq(v.since, 722, "a reload keeps the clock: since")
eq(v.edgeTabOn, false, "and the edge tab's switch")
v = reloaded(s, at(15))
eq(v.since, 0, "3 min not running is rest: since")
eq(v.sinceLong, 900, "and not a long one: since a long rest")
local restored, why = restore(s, at(50))
v = view.at(restored, at(50))
eq(v.since, 0, "38 min not running is rest: since")
eq(v.sinceLong, 0, "and a long one: since a long rest")
check(why:find("taken as rest", 1, true), "the note says so: %s", why)
-- It was taken as rest at the load, so the first ticks bring no "returned":
-- a login is not greeted with the return sound.
expect(work(restored, at(50), at(50, 10)), "")

-- --- what eye_breaks.lua asks before a write: did more than the time move? ---
s = start("worth a write")
work(s, at(0), at(10))
local written = core.saved(s)
local function same()
  return core.sameButTick(written, core.saved(s))
end
tick(s, at(10, 5))
eq(same(), true, "a tick at the screen moves only lastTickAt: same")
core.setEdgeTab(s, false)
eq(same(), false, "the edge tab switched off is a change: same")
written = core.saved(s)
-- Locked from 10:10. The rest clock restarts at every tick from 30 s on:
-- the first is a change, the ones after are that rest running on.
work(s, at(10, 5), at(10, 35), { locked = true })
eq(same(), true, "25 s into a lock nothing was credited: same")
tick(s, at(10, 40), { locked = true })
eq(same(), false, "the rest credited at 30 s is a change: same")
written = core.saved(s)
work(s, at(10, 40), at(20, 5), { locked = true })
eq(same(), true, "the rest running on is not, tick after tick: same")
tick(s, at(20, 10), { locked = true })
eq(same(), false, "until it is a long rest, at 10 min: same")
written = core.saved(s)
work(s, at(20, 10), at(25), { locked = true })
eq(same(), true, "which runs on in its turn: same")
expect(tick(s, at(25, 5)), "returned@1505")
eq(same(), false, "back at the screen the clock stops restarting, a change: same")

-- --- saved state that does not fit raises ------------------------------------
begin("bad saved state")
local function state(fields)
  local t = {
    lastRestAt = 1,
    lastLongRestAt = 1,
    lastTickAt = 3,
    edgeTab = true,
  }
  for key, value in pairs(fields) do
    t[key] = value
  end
  return t
end
raises("edgeTab is a string, not a boolean", "a wrong type", core.new, cfg, state({ edgeTab = "yes" }), at(0))
local short = state({})
short.lastTickAt = nil
raises("lastTickAt is a nil, not a number", "a missing field", core.new, cfg, short, at(0))
raises("lastLongRestAt <= lastRestAt", "clocks out of order", core.new, cfg, state({ lastLongRestAt = 2 }), at(0))
raises(
  "cancelledAt is a string, not a number or nil",
  "a cancel of a wrong type",
  core.new,
  cfg,
  state({ cancelledAt = "x" }),
  at(0)
)
raises(
  "longCancelledAt <= cancelledAt",
  "a long cancel with no cancel",
  core.new,
  cfg,
  state({ longCancelledAt = 2 }),
  at(0)
)
saved.surprise = 1
raises("unknown field: surprise", "an unknown field", core.new, cfg, saved, at(0))

-- --- fmt ----------------------------------------------------------------------
begin("fmt")
for seconds, want in pairs({ [0] = "0m", [59] = "0m", [1380] = "23m", [3600] = "1h00m", [3900] = "1h05m" }) do
  eq(core.fmt(seconds), want, "fmt(" .. seconds .. ")")
end

h.finish()
