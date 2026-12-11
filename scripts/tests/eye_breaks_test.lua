-- The eye-break timing (eye_breaks_core.lua) on a made-up clock: breaks asked
-- for, time away, the lock, sleep, the long break, its screen closed, and the
-- one number
-- the menu bar and edge tab show (eye_breaks_view.lua).
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("eye_breaks_harness")
local menuLines = require("eye_breaks_menu")
local core, view, T0, at, eq, start, tick, work, expect, edgeTabLine =
  h.core, h.view, h.T0, h.at, h.eq, h.start, h.tick, h.work, h.expect, h.edgeTabLine

-- --- no break comes by itself; one asked for is rest when it runs out ---------
local s = start("a break asked for")
expect(work(s, at(0), at(20)), "")
eq(view.at(s, at(20)).title, "+5m", "title before the break, 5 min overdue")
eq(view.at(s, at(20)).overdueMinutes, 5, "which the edge tab's height goes by: overdueMinutes")
-- The height and the number step at the same second.
local v = view.at(s, at(20, 59))
eq(v.title .. " " .. v.overdueMinutes, "+5m 5", "a second before the next minute: title and overdueMinutes")
v = view.at(s, at(21))
eq(v.title .. " " .. v.overdueMinutes, "+6m 6", "and at it")
eq(view.at(s, at(14)).overdueMinutes, nil, "with none due nothing is overdue")
core.breakNow(s, at(20))
v = view.at(s, at(20, 5))
eq(v.breakScreen.long, false, "a short break is up: long")
eq(v.breakScreen.remaining, 25, "seconds left at 5 s in")
eq(v.title, "break", "title under the break screen")
eq(v.due, nil, "nothing is due under the break screen")
eq(edgeTabLine(v), "hidden", "nor is the edge tab up")
local events = work(s, at(20), at(20, 40))
expect(events, "break_done@1230")
eq(events[1].long, false, "the short break ran out: long")
eq(events[1].locked, false, "at the screen: locked")
v = view.at(s, at(20, 40))
eq(v.breakScreen, nil, "the break screen is down")
eq(v.since, 10, "the rest clock restarts at the break's end: since")
eq(v.sinceLong, 1240, "the long clock runs on: since a long rest")
eq(v.title, "15m", "the title counts down to the next break")
expect(work(s, at(20, 40), at(120)), "")

-- --- time without input is away, and resets the clock ------------------------
s = start("idle counts as rest")
work(s, at(0), at(10))
-- No input from 10:00: away once that is 5 min.
expect(work(s, at(10), at(14, 55), { idleSince = at(10) }), "")
eq(view.at(s, at(14, 55)).since, 895, "under 5 min idle the clock runs: since")
expect(work(s, at(14, 55), at(17), { idleSince = at(10) }), "")
eq(view.at(s, at(17)).since, 0, "since while away")
events = work(s, at(17), at(17, 5))
expect(events, "returned@1025")
eq(events[1].away, 425, "back after 7 min 5 s: away")
eq(events[1].sound, true, "with the sound")

-- --- the edge tab's second line: the time without input -------------------------
s = start("idle on the edge tab")
work(s, at(0), at(20))
v = view.at(s, at(20))
eq(v.idle, nil, "typing is no idle time: idle")
eq(v.lastIdle, nil, "and there has been none for the menu: lastIdle")
eq(menuLines.lastIdleLine(v), "Last idle: none of a minute yet", "formatted when no idle yet")
-- No input from 20:00.
work(s, at(20), at(20, 55), { idleSince = at(20) })
v = view.at(s, at(20, 55))
eq(v.idle, nil, "nor is 55 s without input")
eq(v.lastIdle, nil, "for the menu neither")
work(s, at(20, 55), at(21), { idleSince = at(20) })
eq(view.at(s, at(21)).idle, "1m", "a minute without input is")
work(s, at(21), at(24, 55), { idleSince = at(20) })
v = view.at(s, at(24, 55))
eq(edgeTabLine(v) .. " " .. v.idle, "+9m short 4m", "4 min 55 s of it, under the number")
-- At 5 min that is away, a rest: the short break is no longer due.
work(s, at(24, 55), at(25), { idleSince = at(20) })
eq(edgeTabLine(view.at(s, at(25))), "hidden", "5 min of it is a rest, and the edge tab down")
work(s, at(25), at(25, 5))
v = view.at(s, at(25, 5))
eq(v.idle, nil, "input ends it")
-- The menu's stretch stays, as the click that opens the menu is input.
eq(v.lastIdle.from .. "-" .. v.lastIdle.to, at(20) .. "-" .. at(25), "the menu still has the stretch: lastIdle")
local expectedIdle = string.format("Last idle: 5m (%s-%s)", os.date("%H:%M", at(20)), os.date("%H:%M", at(25)))
eq(menuLines.lastIdleLine(v), expectedIdle, "formatted last idle stretch")
eq(menuLines.items(v, s.cfg, {}, function() end)[3].title, expectedIdle, "menu uses the same last idle line")
work(s, at(25, 5), at(30))
work(s, at(30), at(31, 30), { idleSince = at(30) })
v = view.at(s, at(40))
eq(v.lastIdle.from .. "-" .. v.lastIdle.to, at(30) .. "-" .. at(31, 30), "a later one takes its place")

-- --- the lock screen: rest once it has lasted a break's length ---------------
s = start("lock")
work(s, at(0), at(10))
work(s, at(10), at(10, 10), { locked = true })
expect(work(s, at(10, 10), at(10, 15)), "")
eq(view.at(s, at(10, 15)).since, 615, "a 10 s lock is not rest: since")
work(s, at(11), at(11, 30), { locked = true })
eq(view.at(s, at(11, 30)).since, 690, "25 s into a lock is not rest yet: since")
work(s, at(11, 30), at(11, 35), { locked = true })
events = work(s, at(11, 35), at(11, 40))
expect(events, "returned@700")
eq(view.at(s, at(11, 40)).since, 5, "a 30 s lock is rest: since")

-- --- the lock, as eye_breaks.lua ticks it: 30 s apart, and at lock and unlock --
s = start("lock between slow ticks")
work(s, at(0), at(10))
tick(s, at(10, 7), { locked = true }) -- the lock
expect(tick(s, at(10, 30), { locked = true }), "") -- the regular tick under it
-- The unlock ticks twice: still locked, where 35 s of lock is rest, then not.
expect(tick(s, at(10, 42), { locked = true }), "")
eq(view.at(s, at(10, 42)).since, 0, "the clock restarted at the unlock: since")
expect(tick(s, at(10, 42)), "returned@642")
-- A 10 s lock between two regular ticks is not rest, and no return.
tick(s, at(11))
tick(s, at(11, 5), { locked = true })
tick(s, at(11, 15), { locked = true })
expect(tick(s, at(11, 15)), "")
eq(view.at(s, at(11, 15)).since, 33, "a 10 s lock leaves the clock running: since")

-- --- sleep: no ticks, then one with a gap; a long one plays the sound --------
s = start("sleep gap")
work(s, at(0), at(10))
events = work(s, at(40) - 5, at(40, 5))
expect(events, "returned@2405")
eq(events[1].away, 1805, "30 min asleep: away")
eq(events[1].sound, true, "30 min asleep: the sound")
eq(view.at(s, at(40, 5)).since, 5, "since restarts at the wake")
-- Under asleepAfter a gap is a late tick, not sleep.
s = start("late tick")
work(s, at(0), at(10))
expect(work(s, at(11, 55) - 5, at(11, 55)), "")
eq(view.at(s, at(11, 55)).since, 715, "a 115 s gap is no rest: since")
-- Sleep is no guess, so 2 minutes of it is rest where 2 minutes idle is not.
s = start("short sleep")
work(s, at(0), at(10))
events = work(s, at(12) - 5, at(12, 5))
expect(events, "returned@725")
eq(events[1].away, 125, "2 min asleep: away")
eq(events[1].sound, false, "2 min asleep: rest, but no sound")
eq(view.at(s, at(12, 5)).since, 5, "since restarts at the wake")

-- --- a break's countdown runs under a lock, and through sleep ----------------
s = start("lock during a break")
work(s, at(0), at(20))
core.breakNow(s, at(20))
work(s, at(20), at(20, 5))
-- 5 s at the screen and 25 s locked is the break; it ends unseen, which
-- eye_breaks.lua tells the phone.
events = work(s, at(20, 5), at(20, 40), { locked = true })
expect(events, "break_done@1230")
eq(events[1].locked, true, "the break ended under the lock: locked")

s = start("asleep during a break")
work(s, at(0), at(20))
core.breakNow(s, at(20))
work(s, at(20), at(20, 5))
-- The Mac sleeps at 20:05 and wakes at 25:00.
events = work(s, at(25) - 5, at(25, 5))
expect(events, "break_done@1500 returned@1505")
eq(events[1].long, false, "the short break is over at the wake: long")
eq(events[2].longRest, false, "5 min asleep is no long rest")
s = start("asleep during a long break")
work(s, at(0), at(5))
core.longBreakNow(s, at(5))
work(s, at(5), at(5, 5))
-- Asleep from 5:05 to 25:00, twice the long break's length.
events = work(s, at(25) - 5, at(25))
expect(events, "break_done@1500")
eq(events[1].long, true, "the long break is over at the wake: long")
eq(view.at(s, at(25)).sinceLong, 0, "since a long rest")

-- --- the long break: the edge tab says which break its click brings --------------
s = start("long break")
work(s, at(0), at(30))
core.breakNow(s, at(30))
expect(work(s, at(30), at(77)), "break_done@1830")
v = view.at(s, at(77))
eq(v.since, 2790, "at 77 min: since")
eq(v.sinceLong, 4620, "at 77 min: since a long rest")
eq(edgeTabLine(v), "+2m long", "the edge tab is for a long one, 2 min overdue")
eq(core.dueBreakNow(s, at(77)), true, "its click brings the long break")
v = view.at(s, at(77, 10))
eq(v.breakScreen.long, true, "a long break is up: long")
eq(v.breakScreen.remaining, 590, "seconds left at 10 s in")
-- Closed 10 s in: no rest at all.
eq(core.closeBreak(s, at(77, 10)), false, "closed at 10 s is rest")
eq(view.at(s, at(77, 10)).since, 2800, "the clock runs on: since")
-- Again, closed 25 s in: still none. And at 40 s: that was a short break's
-- rest, and not a long one's.
core.dueBreakNow(s, at(77, 20))
eq(core.closeBreak(s, at(77, 45)), false, "closed at 25 s is rest")
core.dueBreakNow(s, at(78))
expect(work(s, at(78), at(78, 40)), "")
eq(core.closeBreak(s, at(78, 40)), true, "closed at 40 s is a short rest")
v = view.at(s, at(78, 40))
eq(v.since, 0, "the rest clock restarts: since")
eq(v.sinceLong, 4720, "the long clock runs on: since a long rest")
eq(edgeTabLine(v), "+3m long", "the edge tab still asks for the long one")
expect(work(s, at(78, 40), at(94)), "")
v = view.at(s, at(94))
eq(edgeTabLine(v), "+19m long", "15 min on both are due, and the number is the long one's")
eq(v.shortWhen, "0m overdue", "the menu's line for the short break")
eq(v.longWhen, "19m overdue", "the menu's line for the long break")
-- Sat through: a long rest.
core.dueBreakNow(s, at(94))
events = work(s, at(94), at(104, 5))
expect(events, "break_done@6240")
eq(events[1].long, true, "the long break ran out: long")
v = view.at(s, at(104, 5))
eq(v.since, 5, "both clocks restart: since")
eq(v.sinceLong, 5, "both clocks restart: since a long rest")
eq(v.due, nil, "and nothing is due")
eq(v.title, "15m", "the title counts down to the short break")
eq(v.shortWhen, "due in 15m", "the menu's line for the short break")
eq(v.longWhen, "due in 1h15m", "the menu's line for the long break")
eq(v.shortLength, "30s", "formatted short break length")
eq(v.longLength, "10m", "formatted long break length")
eq(core.dueBreakNow(s, at(105)), false, "the due break is a long one again")
core.closeBreak(s, at(105, 5))
-- The menu's long break, when none is due.
core.longBreakNow(s, at(110))
v = view.at(s, at(110))
eq(v.breakScreen.long, true, "the menu's long break, with none due: long")
eq(v.breakScreen.remaining, 600, "its seconds left")
eq(core.closeBreak(s, at(110, 5)), false, "closed 5 s in is rest")

-- --- time away: a long rest once it lasts a long break's length --------------
s = start("away and the long clock")
work(s, at(0), at(10))
work(s, at(10), at(14), { locked = true })
events = work(s, at(14), at(14, 5))
expect(events, "returned@845")
eq(events[1].longRest, false, "locked under 4 min is a long rest")
v = view.at(s, at(14, 5))
eq(v.since, 5, "a rest all the same: since")
eq(v.sinceLong, 845, "the long clock ran through it: since a long rest")
work(s, at(14, 5), at(20))
-- Locked from 20:05: 9 min 55 s of it is still no long rest, 10 min is.
work(s, at(20), at(30), { locked = true })
eq(view.at(s, at(30)).sinceLong, 1800, "locked 9 min 55 s, no long rest yet: since a long rest")
work(s, at(30), at(30, 5), { locked = true })
events = work(s, at(30, 5), at(30, 10))
expect(events, "returned@1810")
eq(events[1].longRest, true, "locked 10 min is a long rest")
eq(view.at(s, at(30, 10)).sinceLong, 5, "the long clock restarted: since a long rest")
-- 4 min asleep: rest, not a long one.
work(s, at(30, 10), at(35))
events = work(s, at(39) - 5, at(39, 5))
expect(events, "returned@2345")
eq(events[1].away, 245, "4 min asleep: away")
eq(events[1].longRest, false, "4 min asleep is a long rest")
eq(view.at(s, at(39, 5)).sinceLong, 540, "the long clock ran through the sleep: since a long rest")
-- No input for 5 min is away, so rest; a long one only at 10 min.
work(s, at(40), at(49, 55), { idleSince = at(40) })
v = view.at(s, at(49, 55))
eq(v.since, 0, "idle 9 min 55 s is rest: since")
eq(v.sinceLong, 1190, "and no long rest yet: since a long rest")
work(s, at(49, 55), at(50), { idleSince = at(40) })
eq(view.at(s, at(50)).sinceLong, 0, "idle 10 min is a long rest: since a long rest")

-- --- a minute away leaves a long break up, to run out ------------------------
s = start("lock during a long break")
work(s, at(0), at(5))
core.longBreakNow(s, at(5))
work(s, at(5), at(5, 30))
expect(work(s, at(5, 30), at(6, 30), { locked = true }), "")
events = work(s, at(6, 30), at(6, 35))
expect(events, "returned@395")
eq(events[1].away, 60, "a minute locked: away")
eq(events[1].longRest, false, "a minute locked is a long rest")
eq(view.at(s, at(6, 35)).breakScreen.remaining, 505, "the long break is still up: seconds left")
events = work(s, at(6, 35), at(15, 5))
expect(events, "break_done@900")
eq(events[1].long, true, "and runs out as a long rest: long")

-- --- the screen closed: it goes, the clock and the edge tab stay ----------------
s = start("the break screen closed")
work(s, at(0), at(20))
core.breakNow(s, at(20))
eq(core.closeBreak(s, at(20, 5)), false, "a short break closed is rest")
v = view.at(s, at(20, 5))
eq(v.breakScreen, nil, "closing takes the screen down")
eq(v.since, 1205, "and keeps the clock: since")
eq(edgeTabLine(v), "+5m short", "the edge tab still asks for the break")

-- --- one number: the time to the next break, then how long it is overdue -----
s = start("title and edge tab")
-- { seconds after T0, the menu-bar title, the edge tab: its text and colour }
for _, want in ipairs({
  { 0, "15m", "hidden" },
  { 1, "15m", "hidden" },
  { 60, "14m", "hidden" },
  { 15 * 60 - 1, "1m", "hidden" },
  { 15 * 60, "+0m", "+0m short" },
  { 15 * 60 + 59, "+0m", "+0m short" },
  { 35 * 60, "+20m", "+20m short" },
  { 75 * 60 - 1, "+59m", "+59m short" },
  { 75 * 60, "+0m", "+0m long" },
  { 140 * 60, "+1h05m", "+1h05m long" },
}) do
  v = view.at(s, at(0, want[1]))
  eq(v.title, want[2], "title at " .. want[1] .. " s")
  eq(edgeTabLine(v), want[3], "edge tab at " .. want[1] .. " s")
end
-- Switched off it is hidden, and the break is due all the same: the
-- menu-bar clock goes on saying so.
core.setEdgeTab(s, false)
v = view.at(s, at(45))
eq(edgeTabLine(v), "hidden", "the edge tab switched off")
eq(v.due, "short", "what is due with the edge tab off")
eq(v.edgeTabOn, false, "the switch, for the menu")
-- A short rest at 67:30: the edge tab goes, and is back for the long break
-- alone, with the short one 8 min off.
s = start("edge tab for the long break alone")
work(s, at(0), at(67))
core.breakNow(s, at(67))
expect(work(s, at(67), at(67, 30)), "break_done@4050")
v = view.at(s, at(74, 59))
eq(edgeTabLine(v), "hidden", "a second before the long break is due")
eq(v.title, "1m", "the title counts down to the long break, the nearer one")
eq(v.shortWhen, "due in 8m", "the menu's line for the short break")
eq(edgeTabLine(view.at(s, at(75))), "+0m long", "at 75 min the long one is due")

-- --- break screen date & time -----------------------------------------------
s = start("break screen date and time")
work(s, at(0), at(15))
core.breakNow(s, at(15))
v = view.at(s, at(15, 5))
eq(v.breakScreen.now, at(15, 5), "breakScreen carries the tick timestamp")

local function localTs(day, hour, min)
  return os.time({ year = 2026, month = 12, day = day, hour = hour, min = min, sec = 0 })
end
eq(view.clockText(localTs(10, 18, 26)), "Thu 10 Dec · 18:26", "the date and time as the HUD writes them")
eq(view.clockText(localTs(1, 0, 5)), "Tue 1 Dec · 00:05", "the day as it is, the hour and minute in two digits")

h.finish()
