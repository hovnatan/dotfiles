-- The eye breaks' menu-bar menu: its lines, from what eye_breaks_view.lua shows
-- at the click, and the break choices in it, which hud.lua's pane shows too.
-- `act` is eye_breaks.lua's module, whose functions the choices run.
local core = require("eye_breaks_core")
local view = require("eye_breaks_view")

local span = view.span

local M = {}

-- The break choices, in the menu and hud.lua's pane (by id). The pane retitles
-- short and long, putting their length in its detail line instead.
function M.choices(v, cfg, act)
  return {
    { id = "short", title = "Take a " .. v.shortLength .. " Break Now", fn = act.breakNow },
    { id = "long", title = "Take a " .. v.longLength .. " Break Now", fn = act.longBreakNow },
    -- Always there, so the menu keeps its shape, and greyed out while no
    -- break is due (by request): "Snooze This Break for 10m" and "... for
    -- 30m". With a snooze running the first says why the edge tab is down,
    -- whichever of the two it was: "Break snoozed, 9m left".
    {
      id = "snooze",
      title = v.snoozed and string.format("Break snoozed, %s left", v.snoozed)
        or "Snooze This Break for " .. span(cfg.snoozeFor),
      fn = act.snooze,
      disabled = not v.due,
    },
    {
      id = "long_snooze",
      title = "Snooze This Break for " .. span(cfg.longSnoozeFor),
      fn = act.longSnooze,
      disabled = not v.due,
    },
    { id = "cancel", title = "Cancel This Break", fn = act.cancel, disabled = not v.due },
  }
end

-- The last time without input of a minute or more, for the menu and hud.lua's
-- eye-break pane: the click or key that opened either ended the idle time, so
-- "now" would read 0m; this is the stretch it ended, or an earlier one, and its
-- times say which. As the last tick saw it, 30 s old at most.
--   "Last idle: 7m (12:05-12:12)"
function M.lastIdleLine(v)
  local idle = v.lastIdle
  return idle
      and string.format(
        "Last idle: %s (%s-%s)",
        core.fmt(idle.to - idle.from),
        os.date("%H:%M", idle.from),
        os.date("%H:%M", idle.to)
      )
    or "Last idle: none of a minute yet"
end

-- Every line of the menu, its last the edge tab's switch, which runs
-- `toggleEdgeTab`.
function M.items(v, cfg, act, toggleEdgeTab)
  local items = {
    -- "30s break: 29m overdue (last rest 44m ago)"
    -- "10m break: due in 10m (last 10m rest 1h05m ago)"
    {
      title = string.format("%s break: %s (last rest %s ago)", v.shortLength, v.shortWhen, core.fmt(v.since)),
      disabled = true,
    },
    {
      title = string.format(
        "%s break: %s (last %s rest %s ago)",
        v.longLength,
        v.longWhen,
        v.longLength,
        core.fmt(v.sinceLong)
      ),
      disabled = true,
    },
  }
  table.insert(items, { title = M.lastIdleLine(v), disabled = true })
  -- Says where the edge tab is, while a break is due and it is not on screen.
  -- "Edge tab hidden: Google Chrome keeps the display awake (up 5s every 15m)"
  if v.hiddenBy then
    table.insert(items, {
      title = string.format(
        "Edge tab hidden: %s keeps the display awake (up %s every %s)",
        v.hiddenBy,
        span(cfg.glimpseLength),
        span(cfg.glimpseEvery)
      ),
      disabled = true,
    })
  end
  -- Says why an idle stretch did not reset the clock. An app named here
  -- when no video was on screen belongs in display_wake.lua's IGNORED.
  if v.watched then
    local w = v.watched
    local times = os.date("%H:%M", w.from) .. "-" .. os.date("%H:%M", w.to)
    table.insert(items, {
      title = string.format("Idle %s was not rest: %s kept the display awake", times, w.app),
      disabled = true,
    })
  end
  table.insert(items, { title = "-" })
  for _, item in ipairs(M.choices(v, cfg, act)) do
    table.insert(items, item)
  end
  table.insert(items, { title = "-" })
  table.insert(items, { title = "Show Edge Tab", checked = v.edgeTabOn, fn = toggleEdgeTab })
  return items
end

return M
