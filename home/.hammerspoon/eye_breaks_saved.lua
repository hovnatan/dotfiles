-- What of the eye-break state (eye_breaks_core.lua) outlives a Hammerspoon
-- reload, and its type: the clocks and what the user set. Not the break on
-- screen (s.onBreak), which a reload takes down, nor what the next tick finds
-- again. "or nil" is a field that is not there until there is one, so a state
-- saved without it fits.
local SAVED = {
  lastRestAt = "number",
  lastLongRestAt = "number",
  lastTickAt = "number",
  edgeTab = "boolean",
  cancelledAt = "number or nil",
  longCancelledAt = "number or nil",
  snoozedUntil = "number or nil",
}

local M = {}

-- `saved`, what M.of wrote at the last load, copied into the state `s`. One
-- that does not match SAVED raises: it is not one to guess at.
function M.restore(s, saved)
  for key in pairs(saved) do
    if not SAVED[key] then
      error("saved state has an unknown field: " .. tostring(key))
    end
  end
  for key, kind in pairs(SAVED) do
    local value = saved[key]
    if not kind:find(type(value), 1, true) then
      error(string.format("saved state field %s is a %s, not a %s", key, type(value), kind))
    end
    s[key] = value
  end
  -- A long rest is a rest.
  if s.lastLongRestAt > s.lastRestAt then
    error("saved state does not have lastLongRestAt <= lastRestAt")
  end
  -- A long break's cancel is a cancel.
  if (s.longCancelledAt or 0) > (s.cancelledAt or 0) then
    error("saved state does not have longCancelledAt <= cancelledAt")
  end
end

function M.of(s)
  local out = {}
  for key in pairs(SAVED) do
    out[key] = s[key]
  end
  return out
end

-- Whether two M.of tables, `a` the earlier, differ in nothing but what
-- moves at every tick: lastTickAt, and with it a rest clock while time away
-- runs on, which restarts at each tick and so equals lastTickAt in both.
-- eye_breaks.lua need not write such a one at each second of a break: the
-- core's M.new reads lastTickAt only against asleepAfter, minutes, and a rest
-- clock that is seconds behind is no different.
--
--   a (written)            b (now)                same?
--   rest 11:00, tick 11:20  rest 11:00, tick 11:21  yes: only the tick moved
--   rest 11:00, tick 11:20  rest 11:21, tick 11:21  no: a rest was credited
--   rest 11:21, tick 11:21  rest 11:22, tick 11:22  yes: that rest runs on
--   rest 11:22, tick 11:22  rest 11:30, tick 11:31  no: back, the clock runs
function M.sameButTick(a, b)
  for key in pairs(SAVED) do
    local runsOn = a[key] == a.lastTickAt and b[key] == b.lastTickAt
    if key ~= "lastTickAt" and a[key] ~= b[key] and not runsOn then
      return false
    end
  end
  return true
end

return M
