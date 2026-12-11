-- The eye breaks' canvases: the edge tab while a break is due, and the break
-- screen while one is up. eye_breaks.lua says what to draw at each tick and
-- calls M.init first, with what the clicks on them do.
local uiTheme = require("ui_theme")
local view = require("eye_breaks_view")

local M = {}

-- Set by M.init.
local log, fail, cfg, on

-- opts = { log, fail, cfg, click, snooze, cancel, close, lock }:
-- eye_breaks.lua's log and fail (failure.lua), the core's settings, and what
-- a click on the edge tab, a right click on it, and the break screen's three
-- buttons do.
function M.init(opts)
  for _, key in ipairs({ "log", "fail", "cfg", "click", "snooze", "cancel", "close", "lock" }) do
    if opts[key] == nil then
      error("eye_breaks_draw.init: no " .. key .. " in its options")
    end
  end
  log, fail, cfg, on = opts.log, opts.fail, opts.cfg, opts
end

-- The edge tab: a tab on the screen's right edge, EDGE_TAB_AT of the way down
-- it, up while a break is due. Its colour is the break a click on it
-- brings: red a short one, purple a long one.
--
--        screen edge |
--        +-----------|
--       (    +29m    |   the menu-bar clock's text: the due break is 29
--        +-----------|   minutes overdue
-- Dimensions and text sizes come from ui_theme.lua; corners are rounded on
-- the left only.
local EDGE_TAB_W = uiTheme.edgeTab.w
local EDGE_TAB_H = uiTheme.edgeTab.h
local EDGE_TAB_RADIUS = uiTheme.edgeTab.radius
local EDGE_TAB_TEXT = uiTheme.edgeTab.text
local EDGE_TAB_AT = 0.5
local EDGE_TAB_PAD = uiTheme.edgeTab.pad
-- A second line under the number, smaller: the time without input, once
-- that is a minute (by request; the view's idle), which says how far
-- a rest taken by just stopping has got. It is as old as the last tick,
-- 30 s at most.
--
--        +-----------|
--       (    +29m    |   29 minutes overdue,
--       (     3m     |   and no key or mouse for 3 of them
--        +-----------|
local EDGE_TAB_IDLE_TEXT = uiTheme.edgeTab.idleText
local EDGE_TAB_IDLE_H = uiTheme.edgeTab.idleH
-- The longer the break is overdue, the taller the edge tab (by request): a
-- step with each minute its number counts (the view's overdueMinutes), so
-- the two change together, EDGE_TAB_H more over EDGE_TAB_DOUBLES_IN minutes, to
-- EDGE_TAB_MAX of the screen's height at most. It grows about the point
-- EDGE_TAB_AT down it, its middle, which stays where it was on the screen.
-- And never less than `lines`, the height of the text on it: with the
-- idle line that is 45, which the first minutes' heights are under.
--
--   overdue   height   with the idle line
--   +0m        30       45    EDGE_TAB_H; the two lines
--   +1m        36       45    and so for all of that minute
--   +2m        42       45
--   +5m        60       60
--   +20m      150      150
--   +1h       390      390    or EDGE_TAB_MAX of the screen: 300 on one 900 high
local EDGE_TAB_DOUBLES_IN, EDGE_TAB_MAX = 5, 1 / 3
local function edgeTabHeight(overdueMinutes, screenHeight, lines)
  local grown = math.floor(EDGE_TAB_H * (1 + overdueMinutes / EDGE_TAB_DOUBLES_IN))
  return math.max(lines, math.min(grown, math.floor(screenHeight * EDGE_TAB_MAX)))
end
-- The due break's tone: of the HUD Tile's Badge (hud.lua), and, as a fill
-- under white pill text, of the edge tab and the menu-bar clock
-- (eye_breaks.lua).
local DUE_TONES = { short = "red", long = "purple" }
local PILL_TEXT = { hex = uiTheme.pill.text }
function M.dueTone(due)
  return DUE_TONES[due] or fail("no colour for a break called " .. tostring(due))
end
function M.dueColor(due)
  return uiTheme.pillFill(M.dueTone(due))
end
-- Above other apps' windows, on every Space, and over full-screen apps.
-- A canvas with it is deleted when it comes down, never kept hidden to be
-- shown again: macOS takes a hidden one off its Spaces (the edge tab, below).
local ON_TOP = { "canJoinAllSpaces", "stationary", "fullScreenAuxiliary" }

-- The two canvas elements everything here is drawn from: a filled
-- rectangle (rounded by `radius`, if given; the whole canvas with no
-- `frame`; edged in `stroke`, if given) and a line of centred text in `color`.
local function fill(color, radius, frame, stroke)
  return {
    type = "rectangle",
    action = stroke and "strokeAndFill" or "fill",
    fillColor = color,
    strokeColor = stroke,
    strokeWidth = stroke and 1,
    roundedRectRadii = radius and { xRadius = radius, yRadius = radius },
    frame = frame,
  }
end
local function centredText(str, size, color, frame)
  return {
    type = "text",
    text = str,
    textSize = size,
    textColor = color,
    textAlignment = "center",
    frame = frame,
  }
end

-- --- the edge tab ----------------------------------------------------------------

-- It sits on the right edge of the screen with the focused window. A click
-- on it starts the due break (so it takes the clicks on its own rectangle;
-- they do not reach the window, or the scroll bar, under it), without
-- taking focus.
--
-- A new canvas each time the edge tab goes up, deleted when it comes down,
-- and never one kept hidden in between: when a full-screen Space is
-- removed (an app's full-screen window closes), macOS leaves a hidden
-- window on Desktop 1 alone, and shown again it is drawn over no
-- full-screen Space. Seen 2026-11-20, with the one canvas this had then:
--
--   05:04:26  edge tab down for a video        canvas hidden
--   05:05:17  a full-screen Space removed   macOS: that window -> Desktop 1
--   05:05:26  edge tab up again                up, as far as this file knew;
--                                           drawn on Desktop 1 only
--
-- Nothing brought that window back (hide and show, its behaviour or its
-- level set again); a new canvas joins every Space. One that is up when
-- the Space goes keeps them all: both tried with stand-in canvases that
-- day, so nothing here watches for an edge tab that is up and not drawn.
--
-- M.edgeTab is that canvas while the edge tab is up, and nil while it is down;
-- on M so that a shell can look at it:
--   hs -q -c 'local t = require("eye_breaks_draw").edgeTab return t and t:isOccluded()'
-- true there, on a full-screen Space, is the fault above.
local function newEdgeTab()
  local canvas = hs.canvas.new({ x = 0, y = 0, w = EDGE_TAB_W, h = EDGE_TAB_H })
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:behavior(ON_TOP)
  canvas:clickActivating(false)
  -- Wider than the canvas by the radius: the right corners fall outside it
  -- and are cut off, which leaves that side square against the edge; and as
  -- tall as the canvas, whatever height drawEdgeTab gives that. The colour,
  -- the text and where the text sits are drawEdgeTab's too, at each draw.
  canvas[1] = fill(M.dueColor("short"), EDGE_TAB_RADIUS, { x = 0, y = 0, w = EDGE_TAB_W + EDGE_TAB_RADIUS, h = "100%" })
  canvas[2] = centredText("", EDGE_TAB_TEXT, PILL_TEXT)
  canvas[3] = centredText("", EDGE_TAB_IDLE_TEXT, PILL_TEXT)
  canvas:canvasMouseEvents(true)
  -- A click takes the due break. A ctrl-click, macOS's other way to
  -- right-click, snoozes it as a right click does (below).
  canvas:mouseCallback(function(_, message)
    if message ~= "mouseDown" then
      return
    end
    if hs.eventtap.checkKeyboardModifiers().ctrl then
      on.snooze()
    else
      on.click()
    end
  end)
  return canvas
end

-- A right click on the edge tab snoozes the due break (by request), as the
-- menu's "Snooze This Break" does. The canvas calls back "mouseDown" for
-- every button without saying which, and the buttons read at that moment
-- are up again after a quick click, so the right button is caught as its
-- own event, on a tap that runs only while the edge tab is up (drawEdgeTab
-- starts it, closeEdgeTab stops it):
--
--   right button down, on the edge tab  --> swallowed; snooze
--   right button up after it         --> swallowed too, so that nothing
--                                        under the edge tab gets half a click
--   any other right click            --> passed on untouched
local TYPES = hs.eventtap.event.types
local swallowUp = false
local rightTap = hs.eventtap.new({ TYPES.rightMouseDown, TYPES.rightMouseUp }, function(event)
  if event:getType() == TYPES.rightMouseUp then
    local mine = swallowUp
    swallowUp = false
    return mine
  end
  local at, f = event:location(), M.edgeTab and M.edgeTab:frame()
  if not (f and at.x >= f.x and at.x < f.x + f.w and at.y >= f.y and at.y < f.y + f.h) then
    return false
  end
  swallowUp = true
  -- Once the tap has answered: macOS switches off a tap that is slow to,
  -- and snoozing is a whole step.
  M.snoozing = hs.timer.doAfter(0, on.snooze)
  return true
end)
M.rightTap = rightTap

-- The tap on, for an edge tab that is up. macOS can switch a tap off by itself
-- (one that was slow to answer); a draw of an edge tab that `wasUp` already
-- finds that here and starts it again, with a line in the log.
local function listenForRightClicks(wasUp)
  if rightTap:isEnabled() then
    return
  end
  if wasUp then
    log("macOS had switched off the tap for right clicks on the edge tab: starting it again")
  end
  rightTap:start()
  if not rightTap:isEnabled() then
    fail("could not start the event tap for right clicks on the edge tab: does Hammerspoon have Accessibility access?")
  end
end

-- The edge tab down: its canvas deleted, and the tap off with it. M.edgeTab is
-- cleared before the delete, as closeBreakScreen does, so that a delete that
-- raises leaves no dead canvas for the next draw to use.
function M.closeEdgeTab()
  local canvas = M.edgeTab
  if not canvas then
    return
  end
  M.edgeTab = nil
  swallowUp = false
  rightTap:stop()
  canvas:delete()
end

-- The edge tab with `text` on it, and `idle` under that if given, in the
-- colour of `due` and as tall as `overdueMinutes` makes it; down, its
-- canvas deleted, with no text.
function M.drawEdgeTab(text, due, overdueMinutes, idle)
  -- No screen at all (lid shut, displays asleep) has nowhere to draw.
  local screen = text and hs.screen.mainScreen()
  if not screen then
    M.closeEdgeTab()
    return
  end

  local f = screen:frame()
  -- The text is the number's EDGE_TAB_H, and the idle line's height in it.
  local lines = EDGE_TAB_H + (idle and EDGE_TAB_IDLE_H or 0)
  local height = edgeTabHeight(overdueMinutes, f.h, lines)
  -- A new canvas is drawn in full before it is shown (below), so that it
  -- does not come up empty at the screen's corner first.
  local new = not M.edgeTab
  if new then
    M.edgeTab = newEdgeTab()
  end
  local tab = M.edgeTab
  tab:frame({
    x = f.x + f.w - EDGE_TAB_W,
    y = f.y + math.floor((f.h - height) * EDGE_TAB_AT),
    w = EDGE_TAB_W,
    h = height,
  })
  tab[1].fillColor = M.dueColor(due)
  -- The text keeps to the middle of a taller edge tab. From `top` down:
  -- EDGE_TAB_PAD, the number, the idle line where the number's lower padding
  -- would be, and that padding under it (its box runs to there, for a
  -- text line is taller than its letters).
  local top = (height - lines) / 2
  local idleTop = top + EDGE_TAB_H - EDGE_TAB_PAD
  tab[2].text = text
  tab[2].frame = { x = 0, y = top + EDGE_TAB_PAD, w = EDGE_TAB_W, h = EDGE_TAB_H - EDGE_TAB_PAD }
  tab[3].text = idle or ""
  tab[3].frame = { x = 0, y = idleTop, w = EDGE_TAB_W, h = EDGE_TAB_IDLE_H + EDGE_TAB_PAD }
  if new then
    tab:show()
  end
  listenForRightClicks(not new)
end

-- --- the break screen ---------------------------------------------------------

-- One canvas per screen while a break is up, and Esc bound to Close. The
-- canvases take clicks (they have a mouse callback), so the apps under them
-- get none; the keyboard stays with the focused app.
--
-- A break screen left up by an error would cover every display with nothing
-- running to take it down, so: Esc is bound before any canvas shows, each
-- canvas is recorded before the next is made, and M.closeBreakScreen() takes down
-- whatever part exists (eye_breaks.lua's error paths call it).
--
-- The display is not kept awake under it, by request (it was, for a day):
-- a long break outlasts the display's sleep timer, and the Mac should lock
-- with nobody at it, as it does when the display sleeps. So the countdown
-- goes dark part-way; the Lock button locks at once, and a break that ends
-- under the lock tells the phone (eye_breaks.lua's step), as nothing can
-- draw over the lock screen.
local breakScreens, breakScreenLong, escKey = nil, nil, nil
local CLOCK = 2 -- index of the date/time element below
local COUNT = 5 -- index of the countdown element below

local BREAK_PALETTE = uiTheme.palette("dark")
local BREAK_BG = { hex = BREAK_PALETTE["shell-bg"], alpha = 0.94 }
local BREAK_FG = { hex = BREAK_PALETTE.fg }
local BREAK_SUB = { hex = BREAK_PALETTE.sub }
local BREAK_HINT = { hex = BREAK_PALETTE.meta }
local BREAK_BTN_FILL = { hex = BREAK_PALETTE.surface }
local BREAK_BTN_STROKE = { hex = BREAK_PALETTE["shell-edge"] }

local function button(id, caption, x, y)
  local w, h = 180, 40
  local box = fill(BREAK_BTN_FILL, 8, { x = x, y = y, w = w, h = h }, BREAK_BTN_STROKE)
  local text = centredText(caption, 17, BREAK_FG, { x = x, y = y + 9, w = w, h = h - 9 })
  box.id, box.trackMouseDown = id, true
  text.id, text.trackMouseDown = id .. "_caption", true
  return box, text
end

local function breakScreenFor(screen, long)
  local f = screen:fullFrame()
  local mid = f.h / 2
  local function text(str, size, color, y, h)
    return centredText(str, size, color, { x = 0, y = y, w = f.w, h = h })
  end

  local canvas = hs.canvas.new(f)
  canvas:level(hs.canvas.windowLevels.screenSaver)
  canvas:behavior(ON_TOP)
  canvas:clickActivating(false)
  canvas:appendElements(fill(BREAK_BG))
  canvas:appendElements(text("", 22, BREAK_SUB, mid - 216, 32)) -- CLOCK
  canvas:appendElements(text(long and "Long break" or "Look away", 64, BREAK_FG, mid - 160, 84))
  canvas:appendElements(
    text(long and "Get up and walk off" or "Rest your eyes on something far off", 22, BREAK_SUB, mid - 60, 32)
  )
  canvas:appendElements(text("", 48, BREAK_FG, mid, 64)) -- COUNT
  -- Three buttons, 180 wide and 20 apart, about the middle.
  canvas:appendElements(button("cancel", "Cancel This Break", f.w / 2 - 290, mid + 110))
  canvas:appendElements(button("close", "Close (Esc)", f.w / 2 - 90, mid + 110))
  canvas:appendElements(button("lock", "Lock Screen", f.w / 2 + 110, mid + 110))
  local hints = { "Cancelled, the next break is due a whole interval on; closed, this one stays due" }
  if long then
    local hint = "Up for %s, it counts as a short break when cancelled or closed"
    table.insert(hints, string.format(hint, view.span(cfg.breakLength)))
  end
  table.insert(hints, "Locked, the break runs on, and its end is sent to the phone")
  for i, hint in ipairs(hints) do
    canvas:appendElements(text(hint, 15, BREAK_HINT, mid + 170 + 26 * (i - 1), 24))
  end
  -- A button is two elements, "close" and "close_caption"; a click on either.
  local buttons = { cancel = on.cancel, close = on.close, lock = on.lock }
  canvas:mouseCallback(function(_, message, id)
    local pressed = message == "mouseDown" and buttons[tostring(id):match("^%a+")]
    if pressed then
      pressed()
    end
  end)
  return canvas
end

function M.closeBreakScreen()
  local canvases, key = breakScreens or {}, escKey
  breakScreens, breakScreenLong, escKey = nil, nil, nil
  for _, canvas in ipairs(canvases) do
    canvas:delete()
  end
  if key then
    key:delete()
  end
end

function M.drawBreakScreen(o)
  if not o then
    M.closeBreakScreen()
    return
  end

  -- The other kind of break than the one on screen (a long one asked for
  -- from the shell under a short one): its screen is built anew.
  if breakScreens and breakScreenLong ~= o.long then
    M.closeBreakScreen()
  end
  if not breakScreens then
    escKey = hs.hotkey.bind({}, "escape", function()
      on.close()
    end)
    breakScreens, breakScreenLong = {}, o.long
    for _, screen in ipairs(hs.screen.allScreens()) do
      table.insert(breakScreens, breakScreenFor(screen, o.long):show())
    end
  end
  -- "17" for the short break, "9:32" for the long one.
  local count = o.long and string.format("%d:%02d", o.remaining // 60, o.remaining % 60) or tostring(o.remaining)
  local clock = view.clockText(o.now)
  for _, canvas in ipairs(breakScreens) do
    canvas[CLOCK].text = clock
    canvas[COUNT].text = count
  end
end

-- Whether a break screen is up.
function M.breakScreenUp()
  return breakScreens ~= nil
end

return M
