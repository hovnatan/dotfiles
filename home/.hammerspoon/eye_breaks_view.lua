-- What the eye-break state (eye_breaks_core.lua) shows at a moment: the
-- menu-bar clock and the edge tab, the break screen's countdown and date and
-- time, and the menu's lines. The menu bar and the edge tab show one number, the same in
-- both: the time until the next break is due, and once one is, how long it
-- has been. (The edge tab had the time worked and the time to the short
-- break, and the menu bar the time since a rest: three numbers for one
-- question, so they went, by request.) Under it the edge tab has the time
-- without input, once that is a minute (by request): how far a rest taken by
-- just stopping has got, see M.at.
--
--   since a rest   since a 10 min rest   shown
--   17m            17m                   "3m"    plain: a short break in 3 min
--   49m            1h05m                 "+29m"  red: it is 29 min overdue
--   8m             1h17m                 "+2m"   purple: the long one is, 2 min
local core = require("eye_breaks_core")

local M = {}

-- A break's due time, `seconds` ahead (or behind, when 0 or less), as the
-- menu bar shows it and as the menu says it. Ahead it is rounded up, so
-- that the last minute reads "1m" and not "0m"; behind, down.
--   241 -> "5m",        240 -> "4m",        0 -> "+0m",        -1740 -> "+29m"
--   241 -> "due in 5m", 240 -> "due in 4m", 0 -> "0m overdue", -1740 -> "29m overdue"
local function countdown(seconds)
  return seconds > 0 and core.fmt(seconds + 59) or "+" .. core.fmt(-seconds)
end
local function when(seconds)
  return seconds > 0 and "due in " .. core.fmt(seconds + 59) or core.fmt(-seconds) .. " overdue"
end

-- 30 -> "30s", 600 -> "10m": a break's length, for the menu and the screen.
function M.span(seconds)
  return seconds < 60 and string.format("%ds", seconds) or core.fmt(seconds)
end

local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- "Thu 10 Dec · 18:26" in local time, for the screen: the date and time as
-- the HUD writes them (hud.js's clockText).
function M.clockText(now)
  -- os.date reads the clock itself when handed nil.
  assert(type(now) == "number", "eye_breaks_view.clockText: now must be a number")
  local t = os.date("*t", now)
  return string.format("%s %d %s · %02d:%02d", DAYS[t.wday], t.day, MONTHS[t.month], t.hour, t.min)
end

-- What to show at `now`:
--   since        s since the last rest
--   sinceLong    s since the last rest of a long break's length
--   shortWhen    the short break against its due time, for the menu and
--                hud.lua's pane:
--                "due in 3m" or "29m overdue"
--   longWhen     the same for the long break
--   shortLength  the short break's length ("30s")
--   longLength   the long break's length ("10m")
--   title        the menu-bar clock, and the edge tab's text: the time until
--                the next break is due ("3m"), then how long the due one
--                has been ("+29m"); "break" while one is on screen
--   breakScreen  { remaining = <s>, long = <bool>, now = <epoch s> } while a
--                break is on screen, else nil
--   due          the break that is due, which a click on the edge tab brings:
--                "short" (breakAfter since the last rest or cancel) or "long" (which
--                wins); nil when none is, as under a break screen. It
--                colours the edge tab and the menu-bar clock.
--   overdueMinutes  the minutes the due break has been due, the number
--                in the title ("+29m" is 29); nil when none is due. The
--                edge tab's height goes by it, so the two step together.
--   edgeTab      whether the edge tab is up: a break is due, the edge tab is
--                switched on, and nothing hides it, or it does and this is
--                a glimpse
--   hiddenBy     the app whose video (or call) the edge tab stays down over,
--                as of the last tick; nil when the edge tab is not wanted
--   glimpse      whether the edge tab is up over that app for a moment: the
--                glimpseLength after it went up. Ticks must then come by
--                the second, to take it down on time.
--   watched      { app = <name>, from = <epoch s>, to = <epoch s> }: the
--                last idle stretch that was not rest because that app kept
--                the display awake. Only while it explains the clock, i.e.
--                until the next rest; else nil.
--   edgeTabOn      the edge tab's toggle, for the menu
--   snoozed      the time a snooze still runs, as the title counts it
--                ("14m"); nil with none
--   idle         the time without input, as of the last tick, for the
--                edge tab's second line: "3m"; nil under a minute, which is
--                working. It is the time that makes it away at awayAfter,
--                so it counts from a video's end, not through it:
--                  no input since 10:00, at 10:03          "3m"
--                  the same, a video playing all along     nil
--                  that video ended at 10:20, at 10:22     "2m"
--   lastIdle     { from = <epoch s>, to = <epoch s> }: the last such time
--                of a minute or more, running still or over, for the
--                menu; nil when there has been none since the load
function M.at(s, now)
  local due, shortIn, longIn, snoozedFor = core.dueAt(s, now)
  local v = {
    since = now - s.lastRestAt,
    sinceLong = now - s.lastLongRestAt,
    shortWhen = when(shortIn),
    longWhen = when(longIn),
    shortLength = M.span(s.cfg.breakLength),
    longLength = M.span(s.cfg.longBreakLength),
    edgeTabOn = s.edgeTab,
    snoozed = snoozedFor and countdown(snoozedFor),
    idle = core.wholeMinutes(s.idleFor) >= 1 and core.fmt(s.idleFor) or nil,
    lastIdle = s.lastIdle,
    watched = s.watch and s.watch.to > s.lastRestAt and s.watch or nil,
  }

  local b = s.onBreak
  if b then
    v.breakScreen = { remaining = math.max(0, b.from + b.length - now), long = b.long, now = now }
    v.title = "break"
    return v
  end

  -- The number is the due break's, the long one's when both are; with
  -- neither due, the nearer one's.
  local dueIn = due == "long" and longIn or math.min(shortIn, longIn)
  v.due = due
  v.title = countdown(dueIn)
  v.overdueMinutes = due and core.wholeMinutes(-dueIn) or nil
  local wanted = s.edgeTab and due ~= nil
  v.hiddenBy = wanted and s.hiding or nil
  v.glimpse = v.hiddenBy ~= nil and core.sinceEdgeTabUp(s, now) < s.cfg.glimpseLength
  v.edgeTab = wanted and (not v.hiddenBy or v.glimpse)
  return v
end

return M
