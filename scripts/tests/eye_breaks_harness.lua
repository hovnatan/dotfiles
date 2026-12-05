-- What the eye-break tests share: eye_breaks_core.lua, the real module, on a
-- made-up clock, and the checks. Each test file requires this, with the
-- repo path and the event log's as its arguments (eye_breaks_test.sh):
--
--   test --work()/tick()--> core.tick --> events (break_done, returned, ...)
--   test --core.closeBreak() etc--> state   --> view.at: title, edge tab, break screen
--
-- Every scenario starts at T0, and names times as minutes after it.
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local core = require("eye_breaks_core")
local view = require("eye_breaks_view")
-- The scenarios' own timings, every setting named, and not core.defaults:
-- those are tuned by taste (the short break went from every 15 min to every
-- 20, by request), and each time below would move with them. A setting the
-- core gains or loses fails the check under eq().
local cfg = {
  breakLength = 30,
  breakAfter = 15 * 60,
  longBreakLength = 10 * 60,
  longBreakAfter = 75 * 60,
  awayAfter = 5 * 60,
  asleepAfter = 2 * 60,
  returnSoundAfter = 5 * 60,
  glimpseEvery = 15 * 60,
  glimpseLength = 5,
  snoozeFor = 10 * 60,
  longSnoozeFor = 30 * 60,
}
-- Any moment does: the core reads no calendar, only differences of times.
local T0 = 1800000000

-- Seconds since the epoch at `minutes` (and `seconds`) after T0.
local function at(minutes, seconds)
  return T0 + minutes * 60 + (seconds or 0)
end

local checks = 0
local function check(cond, fmt, ...)
  checks = checks + 1
  if not cond then
    local msg = string.format(fmt, ...)
    note("FAIL %s", msg)
    error("[" .. scenario .. "] " .. msg, 2)
  end
end

-- eq(core.fmt(1380), "23m", "fmt(1380)"): a check that says what it got.
local function eq(got, want, what)
  check(got == want, "%s: got %s, expected %s", what, tostring(got), tostring(want))
end

for key in pairs(core.defaults) do
  eq(type(cfg[key]), "number", "the test's settings have the core's " .. key)
end
for key in pairs(cfg) do
  eq(type(core.defaults[key]), "number", "the core has the test's setting " .. key)
end

-- fn(...) must raise, with `pattern` (plain text) in the error.
local function raises(pattern, what, fn, ...)
  local ok, err = pcall(fn, ...)
  check(not ok and tostring(err):find(pattern, 1, true), "%s must raise '%s', got: %s", what, pattern, tostring(err))
end

local function begin(name)
  scenario = name
  note("start")
end

-- A first-run state at T0.
local function start(name)
  begin(name)
  return core.new(cfg, nil, at(0))
end

-- `s` as a Hammerspoon reload at `now` restores it, and the note on what
-- the time not running was taken for.
local function restore(s, now)
  local restored, why = core.new(cfg, core.saved(s), now)
  note("restore: %s", why)
  return restored, why
end

-- What is shown at `now`, right after such a reload.
local function reloaded(s, now)
  return view.at(restore(s, now), now)
end

-- One tick at `now`, with the user typing (idle 1 s) unless `obs` says
-- otherwise. obs.idleSince = <epoch s> is no input since then: idle grows
-- with the clock. Returns the events, each with the time it came at.
local function tick(s, now, obs)
  local o = { now = now, idle = 1, locked = false, watching = function() end }
  for key, value in pairs(obs or {}) do
    o[key] = value
  end
  if o.idleSince then
    o.idle, o.idleSince = now - o.idleSince, nil
  end
  local events = core.tick(s, o)
  for _, event in ipairs(events) do
    event.at = now
    note("+%ds %s", now - T0, event.kind)
  end
  return events
end

-- Tick every 5 s over (from, to]. Any spacing under asleepAfter does;
-- eye_breaks.lua's own ticks are 30 s apart, and 1 s during a break.
local function work(s, from, to, obs)
  local events = {}
  for now = from + 5, to, 5 do
    for _, event in ipairs(tick(s, now, obs)) do
      table.insert(events, event)
    end
  end
  return events
end

-- "break_done@1230 returned@1505": what came, and when after T0.
local function summary(events)
  local parts = {}
  for _, event in ipairs(events) do
    table.insert(parts, event.kind .. "@" .. (event.at - T0))
  end
  return table.concat(parts, " ")
end

local function expect(events, want)
  check(summary(events) == want, "events were '%s', expected '%s'", summary(events), want)
end

-- "+29m short": the edge tab's text and its colour, or "hidden".
local function edgeTabLine(v)
  return v.edgeTab and v.title .. " " .. v.due or "hidden"
end

-- The last line of a test file: how many checks passed.
local function finish()
  scenario = "done"
  note("PASS: %d checks", checks)
end

return {
  core = core,
  view = view,
  cfg = cfg,
  T0 = T0,
  at = at,
  check = check,
  eq = eq,
  raises = raises,
  begin = begin,
  start = start,
  restore = restore,
  reloaded = reloaded,
  tick = tick,
  work = work,
  summary = summary,
  expect = expect,
  edgeTabLine = edgeTabLine,
  note = note,
  finish = finish,
}
