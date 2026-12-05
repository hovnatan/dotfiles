-- The eye-break timing (eye_breaks_core.lua) on a made-up clock, with a video
-- keeping the display awake: idle but not away, the edge tab down over it and
-- its glimpses; and a due break snoozed or cancelled.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("eye_breaks_harness")
local core, view, cfg, at, check, eq, begin, start, reloaded, tick, work, expect, edgeTabLine =
  h.core, h.view, h.cfg, h.at, h.check, h.eq, h.begin, h.start, h.reloaded, h.tick, h.work, h.expect, h.edgeTabLine

-- --- a playing video: idle, but not away -------------------------------------
local s = start("watching is not rest")
work(s, at(0), at(10))
local asked = 0
local function chrome()
  asked = asked + 1
  return "Google Chrome"
end
-- No input from 10:00, and Chrome keeps the display awake until 30:00.
-- From 15:00 that is 5 min idle, and a break is due: both ask about Chrome.
-- The break came due under the video, so the edge tab shows at once, for 5 s,
-- and 15 min later again.
expect(
  work(s, at(10), at(30), { idleSince = at(10), watching = chrome }),
  "edge_tab_hidden@900 edge_tab_glimpse@900 watching@900 edge_tab_glimpse@1800"
)
eq(asked, 181, "asked once a tick from 5 min idle on (181 ticks), not before: times asked")
local v = view.at(s, at(30))
eq(v.idle, nil, "20 min without input under a video is not idle time: idle")
eq(v.since, 1800, "the clock ran through the video: since")
eq(v.due, "short", "so a break is due")
check(
  v.watched and v.watched.app == "Google Chrome" and v.watched.from == at(10) and v.watched.to == at(30),
  "the view says who held the clock, and from when to when"
)
-- The video ends; still no input. Away 5 min after its end, not at once.
expect(work(s, at(30), at(34, 55), { idleSince = at(10) }), "edge_tab_unhidden@1805 watching_ended@1805")
v = view.at(s, at(34, 55))
eq(v.since, 2095, "4 min 55 s after the video the clock still runs: since")
eq(v.idle, "4m", "and the idle time counts from the video's end, not the 24 min since a key")
expect(work(s, at(34, 55), at(35), { idleSince = at(10) }), "")
eq(view.at(s, at(35)).since, 0, "5 min after the video it is rest: since")
local events = work(s, at(35), at(35, 5))
expect(events, "returned@2105")
eq(events[1].away, 305, "away counts from the video's end: away")
eq(view.at(s, at(35, 5)).watched, nil, "after a rest the old stretch explains nothing: watched")

-- --- input ends the watching; the stretch stays for the menu ------------------
s = start("watching, then input")
work(s, at(0), at(10))
work(s, at(10), at(16), { idleSince = at(10), watching = chrome })
expect(work(s, at(16), at(16, 5), { watching = chrome }), "watching_ended@965")
v = view.at(s, at(16, 5))
eq(v.since, 965, "no rest came of it: since")
eq(v.watched and v.watched.to, at(16), "the stretch is still shown once it is over: its end")

-- --- a video keeps the edge tab down; the clock and the title's colour stay ------
s = start("a video hides the edge tab")
work(s, at(0), at(20))
eq(edgeTabLine(view.at(s, at(20))), "+5m short", "the edge tab, 5 min overdue, before the video")
-- A video plays from 20:00 to 22:00, with a key pressed now and then.
asked = 0
expect(work(s, at(20), at(22), { watching = chrome }), "edge_tab_hidden@1205")
eq(asked, 24, "asked once a tick while the edge tab is wanted: times asked")
v = view.at(s, at(22))
eq(edgeTabLine(v), "hidden", "the edge tab over the video")
eq(v.hiddenBy, "Google Chrome", "the app the menu names")
eq(v.due, "short", "the break is as due")
eq(v.title, "+7m", "and the title counts on")
expect(work(s, at(22), at(22, 5)), "edge_tab_unhidden@1325")
v = view.at(s, at(22, 5))
eq(edgeTabLine(v), "+7m short", "the edge tab is back when the video ends")
eq(v.hiddenBy, nil, "and nothing hides it")
-- Switched off, the edge tab is not wanted, and nobody is asked.
core.setEdgeTab(s, false)
asked = 0
expect(work(s, at(22, 5), at(23), { watching = chrome }), "")
eq(asked, 0, "not asked with the edge tab switched off: times asked")
-- A break asked for under the video: its screen comes up, the edge tab is not
-- wanted, and it comes back hidden once the break screen was closed.
core.setEdgeTab(s, true)
work(s, at(23), at(23, 5), { watching = chrome })
core.dueBreakNow(s, at(23, 5))
expect(work(s, at(23, 5), at(23, 10), { watching = chrome }), "edge_tab_unhidden@1390")
core.closeBreak(s, at(23, 10))
expect(work(s, at(23, 10), at(23, 15), { watching = chrome }), "edge_tab_hidden@1395")

-- --- under a video the edge tab comes up for 5 s every 15 min --------------------
s = start("a glimpse of the edge tab under a video")
work(s, at(0), at(20))
-- The edge tab was up until 20:00, when a film starts; a key now and then.
expect(work(s, at(20), at(34, 55), { watching = chrome }), "edge_tab_hidden@1205")
eq(edgeTabLine(view.at(s, at(34, 55))), "hidden", "down for 14 min 55 s: the edge tab")
-- 15 min after it was last up: a glimpse.
expect(tick(s, at(35), { watching = chrome }), "edge_tab_glimpse@2100")
v = view.at(s, at(35))
eq(edgeTabLine(v), "+20m short", "the edge tab at the glimpse")
eq(v.glimpse, true, "which asks for ticks by the second: glimpse")
eq(v.hiddenBy, "Google Chrome", "the menu still names the app")
-- As eye_breaks.lua ticks it: by the second, and down on the fifth.
for second = 1, 4 do
  expect(tick(s, at(35, second), { watching = chrome }), "")
end
eq(edgeTabLine(view.at(s, at(35, 4))), "+20m short", "still up 4 s in")
expect(tick(s, at(35, 5), { watching = chrome }), "")
v = view.at(s, at(35, 5))
eq(edgeTabLine(v), "hidden", "down again after 5 s")
eq(v.glimpse, false, "and the slow ticks are back: glimpse")
-- The next one 15 min after that one began.
expect(work(s, at(35, 5), at(49, 55), { watching = chrome }), "")
expect(tick(s, at(50), { watching = chrome }), "edge_tab_glimpse@3000")
-- The film ends during a glimpse: the edge tab stays, now for good.
expect(tick(s, at(50, 2)), "edge_tab_unhidden@3002")
v = view.at(s, at(50, 2))
eq(edgeTabLine(v), "+35m short", "the edge tab after the film")
eq(v.glimpse, false, "is no glimpse")
eq(edgeTabLine(view.at(s, at(50, 30))), "+35m short", "and is still up half a minute on")
-- Another film at once: the edge tab was just up (50:02), so 15 min pass first.
expect(work(s, at(50, 2), at(64, 57), { watching = chrome }), "edge_tab_hidden@3007")
expect(tick(s, at(65, 2), { watching = chrome }), "edge_tab_glimpse@3902")
-- A click on the edge tab in its glimpse brings the break; closed, the edge tab
-- is down again, and not due up for another 15 min.
core.dueBreakNow(s, at(65, 3))
expect(tick(s, at(65, 4), { watching = chrome }), "edge_tab_unhidden@3904")
eq(view.at(s, at(65, 4)).glimpse, nil, "no glimpse under a break screen")
core.closeBreak(s, at(65, 5))
expect(work(s, at(65, 5), at(80), { watching = chrome }), "edge_tab_hidden@3910")
eq(edgeTabLine(view.at(s, at(80))), "hidden", "14 min 58 s after the last glimpse began: the edge tab")
-- By now the long break is due (75 min), and the glimpse is in its colour.
expect(work(s, at(80), at(80, 10), { watching = chrome }), "edge_tab_glimpse@4805")
eq(edgeTabLine(view.at(s, at(80, 5))), "+5m long", "the edge tab at a glimpse with the long break due")
-- Switched off, the edge tab is not wanted, and there is nothing to glimpse.
core.setEdgeTab(s, false)
expect(work(s, at(80, 10), at(100), { watching = chrome }), "edge_tab_unhidden@4815")
eq(edgeTabLine(view.at(s, at(100))), "hidden", "switched off, no glimpse in 20 min: the edge tab")

-- --- a break that comes due under a video shows at once -----------------------
s = start("due under a video")
work(s, at(0), at(74))
eq(edgeTabLine(view.at(s, at(74))), "+59m short", "the edge tab was up a minute before the film")
-- A short break at 74:00, then a film. The long break comes due at 75:00:
-- the edge tab has not shown since the rest, so it does not wait out 15 min
-- from 74:00.
core.breakNow(s, at(74))
expect(work(s, at(74), at(74, 30)), "break_done@4470")
expect(work(s, at(74, 30), at(76), { watching = chrome }), "edge_tab_hidden@4500 edge_tab_glimpse@4500")
eq(edgeTabLine(view.at(s, at(75))), "+0m long", "the edge tab as the long break comes due")
eq(edgeTabLine(view.at(s, at(75, 5))), "hidden", "and 5 s later")

-- --- the question costs a process: not asked with input, a lock, or sleep ----
s = start("watching is asked only when idle")
asked = 0
work(s, at(0), at(10), { watching = chrome })
work(s, at(10), at(11), { idle = 600, locked = true, watching = chrome })
work(s, at(20) - 5, at(20), { idle = 600, watching = chrome })
eq(asked, 0, "not asked while typing, locked, or just woken: times asked")
eq(view.at(s, at(20)).since, 0, "a lock and a sleep are rest whatever plays: since")

-- --- a due break snoozed: for 10 min (a right click on the edge tab, the menu)
-- --- or for 15 (the menu), and neither is a rest -------------------------------
s = start("a due break snoozed")
work(s, at(0), at(5))
eq(core.snooze(s, at(5)), false, "with no break due there is nothing to snooze: snooze")
eq(view.at(s, at(5)).title, "10m", "and nothing changed: title")
work(s, at(5), at(20))
eq(edgeTabLine(view.at(s, at(20))), "+5m short", "the edge tab before it")
eq(core.snooze(s, at(20)), true, "a due break is snoozed: snooze")
v = view.at(s, at(20))
eq(v.due, nil, "no break is due after it")
eq(edgeTabLine(v), "hidden", "so the edge tab is down")
eq(v.title, "10m", "and the title counts down to its end")
eq(v.shortWhen, "due in 10m", "as the menu's line does")
eq(v.snoozed, "10m", "and the menu's greyed-out item: snoozed")
eq(v.since, 1200, "but it was no rest: since")
expect(work(s, at(20), at(30)), "")
eq(view.at(s, at(29, 59)).title, "1m", "a second before its end: title")
v = view.at(s, at(30))
eq(edgeTabLine(v), "+15m short", "then the break is as overdue as it really is")
eq(v.snoozed, nil, "and nothing is snoozed")
-- Snoozed again, and a break taken inside the 10 min: the next one is due
-- 15 min after that rest (50:30), not at the snooze's end (40:00).
core.snooze(s, at(30))
work(s, at(30), at(35))
core.breakNow(s, at(35))
expect(work(s, at(35), at(35, 30)), "break_done@2130")
eq(view.at(s, at(38)).title, "13m", "inside the snooze the rest's 15 min count: title")

-- The long snooze: the same, for 30 min.
s = start("a due break snoozed for 30 min")
work(s, at(0), at(20))
eq(core.snooze(s, at(20), true), true, "a due break is snoozed: snooze")
v = view.at(s, at(20))
eq(edgeTabLine(v), "hidden", "the edge tab is down")
eq(v.title, "30m", "and the title counts down the long snooze's 30 min")
eq(v.snoozed, "30m", "as the menu's item does: snoozed")
eq(v.since, 1200, "and it was no rest either: since")
expect(work(s, at(20), at(50)), "")
eq(view.at(s, at(49, 59)).title, "1m", "a second before its end: title")
eq(edgeTabLine(view.at(s, at(50))), "+35m short", "then the break is as overdue as it really is")
-- The short snooze after the long one runs its own 10 min.
core.snooze(s, at(50))
eq(view.at(s, at(50)).snoozed, "10m", "a snooze after a long one runs 10 min: snoozed")

-- The long break, snoozed: both are, and it comes back as the long one.
s = start("the long break snoozed")
work(s, at(0), at(77))
eq(edgeTabLine(view.at(s, at(77))), "+2m long", "the edge tab before it")
eq(view.at(s, at(77)).overdueMinutes, 2, "by the long break's time, not the short one's 62 min: overdueMinutes")
core.snooze(s, at(77), true)
v = view.at(s, at(77))
eq(v.title, "30m", "the title after it")
eq(v.longWhen, "due in 30m", "the menu's line for the long break")
eq(v.shortWhen, "due in 30m", "and for the short one, which was due too")
eq(edgeTabLine(view.at(s, at(107))), "+32m long", "30 min on the long one is back")

-- A film over the snooze's end: the edge tab shows the moment the break is due
-- again. With a snooze of 5 min, to tell it from the glimpse that 15 min
-- without the edge tab being anyway.
begin("a snooze ends under a video")
s = core.new(setmetatable({ snoozeFor = 5 * 60 }, { __index = cfg }), nil, at(0))
work(s, at(0), at(20))
core.snooze(s, at(20))
expect(work(s, at(20), at(26), { watching = chrome }), "edge_tab_hidden@1500 edge_tab_glimpse@1500")

-- --- a due break cancelled: the next is due a whole interval on, with no rest --
s = start("a due break cancelled")
work(s, at(0), at(5))
eq(core.cancel(s, at(5)), nil, "with no break due there is nothing to cancel: cancel")
eq(view.at(s, at(5)).title, "10m", "and nothing changed: title")
work(s, at(5), at(20))
eq(edgeTabLine(view.at(s, at(20))), "+5m short", "the edge tab before it")
eq(core.cancel(s, at(20)), "short", "cancel says which break it was")
v = view.at(s, at(20))
eq(edgeTabLine(v), "hidden", "the edge tab is down")
eq(v.title, "15m", "and the next break is a whole 15 min on: title")
eq(v.snoozed, nil, "it is no snooze")
eq(v.since, 1200, "and no rest: since")
expect(work(s, at(20), at(35)), "")
eq(
  edgeTabLine(view.at(s, at(35))),
  "+0m short",
  "the next break is overdue by its own due time, not the cancelled one's"
)
-- A break taken after a cancel: the next is due 15 min after that rest (50:30).
core.breakNow(s, at(35))
expect(work(s, at(35), at(35, 30)), "break_done@2130")
eq(view.at(s, at(40)).title, "11m", "after a rest the 15 min count from the rest: title")

s = start("the long break cancelled")
work(s, at(0), at(77))
eq(edgeTabLine(view.at(s, at(77))), "+2m long", "the edge tab before it")
eq(core.cancel(s, at(77)), "long", "cancel says which break it was")
v = view.at(s, at(77))
eq(v.title, "15m", "the short break, due too, went with it: title")
eq(v.longWhen, "due in 1h15m", "and the long one is a whole 75 min on")
eq(v.sinceLong, 77 * 60, "with no long rest: since a long rest")
work(s, at(77), at(92))
eq(edgeTabLine(view.at(s, at(92))), "+0m short", "15 min on a short break is due")
eq(core.dueBreakNow(s, at(92)), false, "and that is the break a click on the edge tab brings")

s = start("a short break cancelled, the long one near")
work(s, at(0), at(70))
eq(core.cancel(s, at(70)), "short", "the short break is the due one")
eq(view.at(s, at(70)).title, "5m", "the long break is due when it was: title")
-- Under a film, 5 min after the edge tab was last up: no glimpse would be due yet.
expect(work(s, at(70), at(75), { watching = chrome }), "edge_tab_hidden@4500 edge_tab_glimpse@4500")
eq(edgeTabLine(view.at(s, at(75))), "+0m long", "and shows the moment it comes due")

-- Cancelled under its screen: the screen goes first, and the break with it.
s = start("a break cancelled under its screen")
work(s, at(0), at(20))
core.dueBreakNow(s, at(20))
local which, rested = core.cancel(s, at(20, 5))
eq(which, "short", "the break on screen is the one cancelled")
eq(rested, false, "5 s up is rest")
v = view.at(s, at(20, 5))
eq(v.breakScreen, nil, "the screen is down")
eq(v.due, nil, "and no break is due")
-- A long break up for a short one's length: a short rest, and cancelled.
work(s, at(21), at(100))
core.dueBreakNow(s, at(100))
which, rested = core.cancel(s, at(100, 40))
eq(which, "long", "the long break is cancelled")
eq(rested, true, "40 s up is a short rest")
v = view.at(s, at(100, 40))
eq(v.since, 0, "the rest clock restarts: since")
eq(v.longWhen, "due in 1h15m", "the long one is due a whole interval on")
-- With none due (the menu's break, asked for early) only the screen goes.
core.breakNow(s, at(105))
which, rested = core.cancel(s, at(105, 5))
eq(which, nil, "none was due: nothing is cancelled")
eq(rested, false, "5 s up is rest")
eq(view.at(s, at(105, 5)).breakScreen, nil, "and the screen is down")

s = start("a snoozed break is not cancelled")
work(s, at(0), at(20))
core.snooze(s, at(20))
eq(core.cancel(s, at(21)), nil, "a snoozed break is not due, so there is none to cancel")

s = start("a snooze outlasts a reload")
work(s, at(0), at(20))
local unsnoozed = core.saved(s)
core.snooze(s, at(20), true)
eq(core.sameButTick(unsnoozed, core.saved(s)), false, "a snooze is a change to write: same")
work(s, at(20), at(25))
v = reloaded(s, at(25, 2))
eq(v.snoozed, "25m", "after a reload the snooze runs on: snoozed")
eq(edgeTabLine(v), "hidden", "and the edge tab is down")

s = start("a cancel outlasts a reload")
work(s, at(0), at(77))
local uncancelled = core.saved(s)
core.cancel(s, at(77))
eq(core.sameButTick(uncancelled, core.saved(s)), false, "a cancel is a change to write: same")
v = reloaded(s, at(77, 2))
eq(v.title, "15m", "after a reload the short break is due when the cancel put it: title")
eq(v.longWhen, "due in 1h15m", "and the long one")
-- 5 min not running is a short rest, and leaves the long break its cancel.
v = reloaded(s, at(82))
eq(v.title, "15m", "a rest after the cancel is what the short break counts from: title")
eq(v.longWhen, "due in 1h10m", "the long one from its cancel still")

h.finish()
