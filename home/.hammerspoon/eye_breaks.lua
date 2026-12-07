-- Eye breaks: a menu-bar clock that counts down to the next break, the edge
-- tab on the screen's right edge while a break is due, and a break
-- screen when the edge tab is clicked; no break comes up by itself. A short
-- break, 30 seconds, is due 20 minutes after the last rest; a long one, 10
-- minutes, after 75 minutes without a rest of that length. A right click
-- on the edge tab snoozes the due break for 10 minutes; the menu has that
-- too, a snooze of 30, and a cancel, after which the next break is due a
-- whole interval on.
--
--   nothing due       menu bar  3m        plain: a break is due in 3 min
--   short break due   menu bar (+29m)     on red: it is 29 min overdue
--                     edge tab (+29m|     the same number, on red
--   long break due    both      +2m       on purple
--
-- The clock is coloured edge tab or no edge tab; the times since each rest are
-- in the menu. The edge tab stays down while an app keeps the display awake
-- (a playing video): the break is as due, but not in the way. It still
-- comes up for 5 seconds every 15 minutes, so that a film does not bury
-- it. The timing and its settings are eye_breaks_core.lua (the state
-- machine is drawn there), and what it shows eye_breaks_view.lua; this file
-- is its senses, with the canvases in eye_breaks_draw.lua and the menu's
-- lines in eye_breaks_menu.lua:
--
--   hs.timer, every 30 s (1 s during a break,  +
--   or a glimpse of the edge tab), and each lock  |
--   and unlock as it happens ------------------+
--   hs.host.idleTime, lock watcher, -----------+--> core.tick --> events --> log, sound,
--                                              |                             phone (Pushover)
--   display_wake (is a video keeping the       |
--   display awake? then idle is not away,      |
--   and the edge tab stays down)                  |
--                                              |
--   edge-tab click, menu clicks, the break -------+--> core.dueBreakNow / closeBreak /
--   screen's Close button, Esc, and its        |    cancel / snooze /
--   Cancel button; a right click on the        |    setEdgeTab / ...
--   edge tab                                   |
--   (the break screen's Lock button locks      |
--   the screen)                                |
--                                              |
--                                              v
--                    view.at    --> menu-bar title, edge tab, break screen
--                    core.saved --> hs.settings "eye_breaks.state"
--
-- The menu-bar item has the two breaks and the edge tab's switch, which
-- outlives a reload, as a snooze and a cancel do (SAVED in
-- eye_breaks_saved.lua has what is saved). Option-9 anywhere is the edge
-- tab's click from the keyboard, with a break due or not. From a shell:
--   hs -q -c 'require("eye_breaks").breakNow()'
-- also longBreakNow(), dueBreakNow() (the edge tab's click), closeBreak(),
-- lock(), snooze() (a right click on the edge tab), longSnooze(), cancel().
-- Keep the -q: without it Hammerspoon echoes every console line to the
-- connected `hs`. One that was killed used to make print() raise in whatever
-- module logged next (2026-11-17, here: the timer stopped); print_guard.lua
-- unregisters it first now.
local log = require("event_log").new("eye_breaks")
local fail, guarded = require("failure").new("eye_breaks", log)
local core = require("eye_breaks_core")
local displayWake = require("display_wake")
local draw = require("eye_breaks_draw")
local menuLines = require("eye_breaks_menu")
local menubarPill = require("menubar_pill")
local pushover = require("pushover")
local shortcuts = require("shortcuts_registry")
local toast = require("toast")
local view = require("eye_breaks_view")

local span = view.span

local M = {}

local cfg = core.defaults
local SETTINGS_KEY = "eye_breaks.state"
-- Seconds between ticks. Nothing shown is finer than a minute, and a lock
-- or unlock ticks at once (below), so the regular tick can be slow; the
-- break screen counts down by the second, and the edge tab's 5 s glimpse over
-- a video ends by it.
local TICK, BREAK_TICK = 30, 1
local RETURN_SOUND, RETURN_VOLUME = "Glass", 0.3

-- Whole seconds, which is what the saved state holds.
local clock = os.time

-- --- state --------------------------------------------------------------------

local saved = hs.settings.get(SETTINGS_KEY)
local ok, state, restoreNote = pcall(core.new, cfg, saved, clock())
if not ok then
  fail(string.format("%s. Clear it with: hs -q -c 'hs.settings.clear(\"%s\")', then reload", state, SETTINGS_KEY))
end
log("%s", restoreNote)

-- One late tick must not pass for sleep, which the core takes as rest.
if cfg.asleepAfter < 3 * TICK then
  fail(string.format("asleepAfter (%d s) must be at least 3 ticks (%d s)", cfg.asleepAfter, 3 * TICK))
end

-- The canvases, and what their clicks do: the actions below.
draw.init({
  log = log,
  fail = fail,
  cfg = cfg,
  click = function()
    M.dueBreakNow()
  end,
  snooze = function()
    M.snooze()
  end,
  close = function()
    M.closeBreak()
  end,
  cancel = function()
    M.cancel()
  end,
  lock = function()
    M.lock()
  end,
})

-- --- drawing a view, and the timer ----------------------------------------------

local menu = hs.menubar.new(true, "eye_breaks") or fail("could not create the menu-bar item")
M.menu = menu

-- The menu-bar item's face: `title` plain, or on the pill of `due`'s colour.
-- Nothing is redrawn while both stay as they are: the title changes once a
-- minute, and a pill is an image to build.
local shownTitle, shownDue = nil, nil
local function showTitle(title, due)
  if title == shownTitle and due == shownDue then
    return
  end
  if due then
    menu:setTitle("")
    -- false: not a template image, which the menu bar would draw in one colour.
    menu:setIcon(menubarPill.render(title, draw.dueColor(due)), false)
  else
    menu:setIcon(nil)
    menu:setTitle(title)
  end
  shownTitle, shownDue = title, due
end

local stopped = false -- the timer gave up after an error; only a reload restarts it
local step -- below; the timer and render() name each other

local function haltAfterError()
  if M.timer then
    M.timer:stop()
  end
  stopped = true
  draw.closeBreakScreen()
  draw.closeEdgeTab()
  showTitle("breaks: error", nil)
  log("timer stopped after the error above; reload Hammerspoon once it is fixed")
end

local function failAndHalt(msg)
  haltAfterError()
  fail(msg)
end
local runTask = require("task_runner").new(failAndHalt, guarded)

-- One step, from the timer or the lock watcher. A step that raises would
-- raise again at every tick: stop, take down a break screen nothing would
-- now end, and say so in the menu bar, where the frozen clock would
-- otherwise look alive.
local function tick()
  if stopped then
    return
  end
  if not guarded(step) then
    haltAfterError()
  end
end

-- The lock screen is away for certain, where idle time is only a guess.
-- It ticks as it happens, so a lock is timed to the second, not to the
-- 30 s tick it would fall between: the unlock ticks once still locked,
-- which is where a lock of a break's length is credited as rest.
--
--   12:00:07 lock    -> tick (locked): away since 12:00:07
--   12:00:42 unlock  -> tick (locked): 35 s >= 30 s, rest
--                    -> tick (unlocked): "returned"
--
-- At load the watcher has seen nothing yet, so macOS is asked: a reload
-- under the lock screen took it for unlocked, and asked display_wake what
-- was playing to nobody (2026-11-18).
local session = hs.caffeinate.sessionProperties()
  or fail("no session properties from macOS: cannot tell whether the screen is locked")
local locked = session.CGSSessionScreenIsLocked == true
if locked then
  log("loaded under a locked screen")
end
M.lockWatcher = hs.caffeinate.watcher.new(function(event)
  if event == hs.caffeinate.watcher.screensDidLock then
    locked = true
    log("screen locked")
    tick()
  elseif event == hs.caffeinate.watcher.screensDidUnlock then
    tick()
    locked = false
    log("screen unlocked")
    tick()
  end
end)

-- One timer, restarted when the period changes (a break going up or down).
local ticking = nil -- its period
local function schedule(period)
  if ticking == period then
    return
  end
  if M.timer then
    M.timer:stop()
  end
  ticking = period
  M.timer = hs.timer.doEvery(period, tick)
end

-- The state, for the next load. A tick that moved nothing but the time
-- (core.sameButTick: lastTickAt, and a rest clock running on while away)
-- is written only once the written one is half a regular tick old: every
-- 30 s tick, and one in 15 of a break's 1 s ticks, not each (a write is
-- the whole preferences file), at the screen or away from it.
local written = nil
local function save()
  local saved = core.saved(state)
  if written and core.sameButTick(written, saved) and saved.lastTickAt - written.lastTickAt < TICK / 2 then
    return
  end
  hs.settings.set(SETTINGS_KEY, saved)
  written = saved
end

local function render()
  local v = view.at(state, clock())
  showTitle(v.title, v.due)
  draw.drawEdgeTab(v.edgeTab and v.title, v.due, v.overdueMinutes, v.idle)
  draw.drawBreakScreen(v.breakScreen)
  save()
  schedule((v.breakScreen or v.glimpse) and BREAK_TICK or TICK)
  return v
end

local function playReturnSound()
  local sound = hs.sound.getByName(RETURN_SOUND) or fail("no system sound named " .. RETURN_SOUND)
  sound:volume(RETURN_VOLUME):play()
end

-- A break ended under the lock screen, where nothing shows it: the phone
-- is told. The answer comes later, and is only logged: a push that failed
-- has nobody at the screen to alert.
local function tellPhone(long)
  local length = span(long and cfg.longBreakLength or cfg.breakLength)
  pushover.push("Eye break over", string.format("The %s break has ended.", length), function(sent, detail)
    log("phone: %s%s", sent and "" or "NOT told, ", detail)
  end)
end

-- The app keeping the display awake, for the core, which asks at every
-- tick of an idle stretch, and at every tick with the edge tab wanted: pmset
-- runs asynchronously at most once in TICK seconds so it never blocks
-- Hammerspoon's UI/eventtap thread. When the holder changes, tick() runs
-- immediately so the edge tab updates within ~10 ms instead of waiting a tick.
local watch = { at = nil, holder = nil, job = nil }
local function refreshWatching()
  if watch.job and watch.job.running then
    return
  end
  watch.job = displayWake.watchingAsync(runTask, failAndHalt, function(result)
    if stopped then
      return
    end
    local prevApp = watch.holder and watch.holder.app
    watch.at, watch.holder = clock(), result
    local nextApp = result and result.app
    if nextApp ~= prevApp then
      tick()
    end
  end)
end

local function watching()
  local now = clock()
  if not watch.at or now - watch.at >= TICK then
    refreshWatching()
  end
  return watch.holder and watch.holder.app
end

function step()
  local events = core.tick(state, { now = clock(), idle = hs.host.idleTime(), locked = locked, watching = watching })
  -- "both clocks": the long one too, after a rest of a long break's length.
  local function restarted(long)
    return long and "both clocks restarted" or "clock restarted"
  end
  for _, event in ipairs(events) do
    if event.kind == "break_done" then
      log("%s done: %s", event.long and "long break" or "break", restarted(event.long))
      if event.locked then
        tellPhone(event.long)
      end
    elseif event.kind == "returned" then
      log("back after %.0f s away: %s", event.away, restarted(event.longRest))
      if event.sound then
        playReturnSound()
      end
    elseif event.kind == "edge_tab_hidden" then
      -- watch.holder is the answer the core just got, here and below.
      log('edge tab hidden: %s keeps the display awake (%s "%s")', event.app, watch.holder.kind, watch.holder.name)
    elseif event.kind == "edge_tab_glimpse" then
      log("edge tab up for %s over %s: not shown for %s", span(cfg.glimpseLength), event.app, span(cfg.glimpseEvery))
    elseif event.kind == "edge_tab_unhidden" then
      log("edge tab no longer hidden: %s let the display go, or no break is due", event.app)
    elseif event.kind == "watching" then
      log('idle but not away: %s keeps the display awake (%s "%s")', event.app, watch.holder.kind, watch.holder.name)
    elseif event.kind == "watching_ended" then
      log("%s no longer holds the clock (input, lock, or it let the display go)", event.app)
    else
      fail("unknown event from the core: " .. tostring(event.kind))
    end
  end
  render()
end

-- --- actions: the menu, the break screen's buttons, and the shell ---------------

-- A function that applies `change(now)` to the state, steps and logs it:
-- `what`, and after it the string `change` returns, if any, for what shows
-- only once it is done. A step, not only a redraw: whether the edge tab shows
-- hangs on what a tick sees (a video playing), and a break closed under a
-- video would put it up until the next one. Step before log: the screen
-- should follow a click even if the log line cannot be written. With the
-- timer stopped nothing would end a break or move the clock, so an action
-- then only says so.
local function action(what, change)
  return function()
    if stopped then
      toast.show("eye_breaks: stopped after an error; reload Hammerspoon", { tone = "red", seconds = 4 })
      return
    end
    local clean = guarded(function()
      local more = change(clock())
      step()
      log("%s%s", what, more or "")
    end)
    if not clean then
      draw.closeBreakScreen()
    end
  end
end

M.breakNow = action("break asked for", function(now)
  core.breakNow(state, now)
end)
M.longBreakNow = action("long break asked for", function(now)
  core.longBreakNow(state, now)
end)
-- The edge tab's click.
M.dueBreakNow = action("break asked for", function(now)
  return core.dueBreakNow(state, now) and ": the long one, which was due"
end)
-- Not under a break screen: there the press would start its countdown again.
M.hotkey = shortcuts.bind(
  { "alt" },
  "9",
  { id = "eye_break_due", group = "Global", desc = "Start due eye break" },
  function()
    if not draw.breakScreenUp() then
      M.dueBreakNow()
    end
  end
) or fail("could not bind Option-9 for the due break: something else holds that shortcut")

-- A long break up for a short one's length is a short rest, the core says,
-- whether its screen is closed or the break cancelled from it.
local SHORT_REST = ", a long break up long enough for a short rest: clock restarted"
M.closeBreak = action("break screen closed", function(now)
  return core.closeBreak(state, now) and SHORT_REST
end)

-- The due break snoozed, with no screen, for the core's two lengths:
--   M.snooze       10 min: a right click on the edge tab, the menu
--   M.longSnooze   30 min: the menu
local function snoozing(long)
  return action("due break snoozed", function(now)
    local length = long and cfg.longSnoozeFor or cfg.snoozeFor
    local snoozed = core.snooze(state, now, long)
    return snoozed and string.format(": none is due for %s", span(length)) or ": none was due, nothing changed"
  end)
end
M.snooze = snoozing(false)
M.longSnooze = snoozing(true)

-- The menu's and the break screen's Cancel.
M.cancel = action("due break cancelled", function(now)
  local which, rested = core.cancel(state, now)
  return (which and string.format(": the %s one", which) or ": none was due") .. (rested and SHORT_REST or "")
end)

-- The break screen's Lock button: the lock watcher ticks when it has locked.
function M.lock()
  log("lock asked for")
  hs.caffeinate.lockScreen()
end

local function setEdgeTab(on)
  return action(on and "edge tab on" or "edge tab off", function()
    core.setEdgeTab(state, on)
  end)
end

-- Built at each click, so the lines and checkmarks are the state's of then;
-- and drawn at each click, so the menu bar's number is the one its first
-- lines explain (drawn at the last tick, it could be a minute behind them).
-- With the timer stopped the menu bar says so, and is left saying it.
-- Also M.menuItems, to read or click the menu from a shell:
--   hs -q -c 'return require("eye_breaks").menuItems()[3].title'
local function menuItems()
  local v = stopped and view.at(state, clock()) or render()
  return menuLines.items(v, cfg, M, setEdgeTab(not v.edgeTabOn))
end
menu:setMenu(menuItems)
M.menuItems = menuItems

-- view.at's fields, whether the module stopped, and the break actions
-- (hud.lua's eye-break pane).
function M.status()
  local v = view.at(state, clock())
  v.stopped = stopped
  v.actions = menuLines.choices(v, cfg, M)
  v.lastIdleLine = menuLines.lastIdleLine(v)
  return v
end

-- The timer first, which a step that raises stops (tick, above). Then the
-- first step, which draws: a step and not only a draw, so that an edge tab a
-- video hides is not up until the first tick. The lock watcher's ticks
-- stop the timer too, so it starts after.
schedule(TICK)
tick()
M.lockWatcher:start()

return M
