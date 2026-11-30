-- A list to pick from, in a panel of its own: rows in, the picked row's id
-- out. No filter field, unlike hs.chooser (which always has one), and its
-- look is ours: gruvbox, dark or light as macOS is, any size. Page and
-- styles: picker.html.
--
--   local p = picker.new({ onPick = fn(id), onCancel = fn() })
--   p:show({ { id = "<id>", title = "~/.dotfiles", detail = "3 tabs" } },
--          { at = point, selected = 2 })   row 2 selected, under the point
--
--   show --render(rows)--> picker.html --row count--> sized, placed,
--        Hammerspoon activated, shown fully transparent
--   picker.html --"painted" (two animation frames on)--> made opaque;
--        none within REVEAL_SECONDS --> hidden, the keyboard given back, alerted
--   picker.html --"pick" (Return, click)--> hidden, onPick(id), which
--        brings forward what was picked; if it raises, the app in front
--        before is activated again
--   picker.html --"cancel" (Esc)--> hidden, the app in front before
--        activated again, onCancel()
--   panel loses the keyboard (a click elsewhere, Cmd-Tab) --> hidden,
--        onCancel(); nothing reactivated, the user went somewhere
--
-- Hammerspoon is the active app while the picker is up, as hs.chooser
-- does. A pick does not reactivate the app before: onPick activates what
-- was picked, and an activation first would land on the window that was in
-- front, for as long as the switch takes. Not a nonactivating panel, which
-- takes the keys with the other app left in front: that app never learns
-- it lost the keyboard, so hiding the panel does not give it back, and the
-- window picked came forward with no keys reaching it (tried 2026-10-20).
--
-- The page is loaded once, on the first new(), and shared across every picker
-- caller (only one modal panel can hold the keyboard at a time): a webview's
-- first load is about 100 ms (its WebKit process starting), an update after
-- that about 8 ms (2026-10-20). The price is that one process, about 30 MB,
-- regardless of how many modules use a picker.
--
-- Shown transparent because a hidden page does not paint: render() changes its
-- rows, but the window still holds the last opening's frame, and showing it
-- flashed those rows, in their old order, in 3 of 5 openings (2026-11-06). Made
-- opaque once the page has painted, 38 to 69 ms after showing, none of 5 did.
local M = {}

local Panel = {}
Panel.__index = Panel

local Handle = {}
local shared = nil

function Handle:__index(k)
  if k == "open" then
    return shared ~= nil and shared.open and shared.owner == self
  elseif k == "ready" then
    return shared ~= nil and shared.ready
  end
  return Handle[k]
end

local PAGE = hs.configdir .. "/picker.html"
-- Pixels, for both the page's CSS (render() sets them) and the panel's
-- height here: 2 * pad + rows * row. A row fits a title and a detail line
-- (21 + 17 px at these font sizes, measured) with a little to spare; 56 left a
-- title-only row looking double-spaced (2026-11-13).
local SIZES = { row = 44, pad = 6, title = 18, detail = 14 }
-- More rows than this scroll.
local MAX_ROWS = 12
-- Pixels from the panel's left edge to the pointer: inside the rows (they
-- start at `pad`), near their text, with the panel opening to the right.
local POINTER_INSET = 40
-- Of the screen's width: a long title still fits.
local WIDTH_SHARE = 0.32
-- A transparent panel holds the keyboard unseen, so a page that never says it
-- painted must not leave it there. Over ten times the slowest measured.
local REVEAL_SECONDS = 1

-- Every opening, pick and close is logged (event_log.lua), to the file
-- only, e.g.
--   2026-10-20T19:49:08.526Z shown: 5 rows at (648, 484), 614x292, row 2 selected; in front before: com.mitchellh.ghostty
--   2026-10-20T19:49:16.053Z closed: picked pty-ED0B8468-...
local log
log, M.logDir = require("event_log").new("picker", { console = false })

-- fail() alerts and raises; guarded() alerts what no fail() did, the
-- caller's (onPick, onCancel) included (failure.lua).
local fail, guarded = require("failure").new("picker", log)

-- The webview's callbacks, whose errors would go to the Console only.
local function wrap(fn)
  return function(...)
    guarded(fn, ...)
  end
end

local function clamp(v, lo, hi)
  return math.max(lo, math.min(v, hi))
end

local function createSharedPanel()
  local panel = setmetatable({
    ready = false,
    open = false,
    owner = nil,
    -- Which opening this is, so a "painted" from an earlier one is told apart.
    opening = 0,
    -- Which show() call is current, so an overlapping render() callback is dropped.
    renderSeq = 0,
  }, Panel)

  local file = io.open(PAGE)
  if not file then
    fail("cannot read " .. PAGE)
  end
  local page = file:read("a")
  file:close()

  -- What the page sends (window.webkit.messageHandlers.picker).
  local content = hs.webview.usercontent.new("picker")
  content:setCallback(wrap(function(message)
    panel:received(message.body)
  end))

  -- Above other windows and on the Space in front, a full-screen app's
  -- included (as hs.chooser is); borderless, its corners and shadow drawn
  -- by the page on a transparent window.
  local behaviors = hs.drawing.windowBehaviors
  panel.view = hs.webview
    .new({ x = 0, y = 0, w = 1, h = 1 }, {}, content)
    :windowStyle({ "borderless" })
    :allowTextEntry(true)
    :transparent(true)
    :shadow(true)
    :level(hs.drawing.windowLevels.popUpMenu)
    :behavior(behaviors.moveToActiveSpace + behaviors.fullScreenAuxiliary)
    :navigationCallback(wrap(function(action, _, _, err)
      if action == "didFinishNavigation" then
        panel.ready = true
        log("page loaded")
      elseif action == "didFailNavigation" or action == "didFailProvisionalNavigation" then
        fail(string.format("%s did not load: %s", PAGE, hs.inspect(err)))
      end
    end))
    :windowCallback(wrap(function(action, _, state)
      if action == "focusChange" and not state and panel.open then
        local _, owner = panel:close("lost the keyboard", false)
        if owner then
          owner.onCancel()
        end
      end
    end))
  panel.view:html(page)

  -- Delete the shared webview on reload/exit so it is not left to GC after
  -- the new config has loaded.
  local previousShutdown = hs.shutdownCallback
  hs.shutdownCallback = function()
    if shared == panel then
      shared = nil
      panel.view:delete()
    end
    if previousShutdown then
      previousShutdown()
    end
  end

  return panel
end

function M.new(opts)
  if not shared then
    shared = createSharedPanel()
  end
  return setmetatable({
    onPick = assert(opts.onPick, "picker.new: onPick is required"),
    onCancel = opts.onCancel or function() end,
  }, Handle)
end

-- A message from the page: { action = "pick", id = "<id>" },
-- { action = "cancel" } or { action = "painted", opening = 3 }. One after the
-- panel closed (a click as it lost focus) is dropped: the close already
-- answered.
function Panel:received(body)
  local known = type(body) == "table" and (body.action == "pick" or body.action == "cancel" or body.action == "painted")
  if not known then
    fail("the page sent a message this module does not know: " .. hs.inspect(body))
  end
  if not self.open then
    log("%s after closing: dropped", body.action)
    return
  end
  if body.action == "painted" then
    self:reveal(body.opening)
  elseif body.action == "pick" then
    local previous, owner = self:close("picked " .. tostring(body.id), false)
    -- A pick that failed brings nothing forward: the keyboard goes back.
    if owner and not guarded(owner.onPick, body.id) and previous then
      log("onPick failed: back to %s", tostring(previous:bundleID()))
      previous:activate()
    end
  else
    local _, owner = self:close("cancelled", true)
    if owner then
      owner.onCancel()
    end
  end
end

-- Makes the panel opaque, its page having painted `opening`'s rows. An earlier
-- opening's word says nothing of the rows up now.
function Panel:reveal(opening)
  if opening ~= self.opening then
    log("painted opening %s, up is %d: dropped", tostring(opening), self.opening)
    return
  end
  if self.revealTimer then
    self.revealTimer:stop()
    self.revealTimer = nil
  end
  self.view:alpha(1)
  log("painted: opening %d revealed", opening)
end

-- Hides the panel; with `giveBack`, the app in front before it (show) is
-- activated again, so its window has the keyboard: Esc leaves things as
-- they were. Returns that app and the handle that owned the opening.
function Panel:close(why, giveBack)
  self.open = false
  self.renderSeq = self.renderSeq + 1
  local owner = self.owner
  self.owner = nil
  if self.revealTimer then
    self.revealTimer:stop()
    self.revealTimer = nil
  end
  self.view:hide()
  local previous = self.previous
  self.previous = nil
  if giveBack and previous then
    previous:activate()
  end
  log("closed: %s%s", why, giveBack and previous and (", back to " .. tostring(previous:bundleID())) or "")
  return previous, owner
end

-- Shows `rows` with row `opts.selected` (1-based) selected and under the
-- point `opts.at`, so a click there without moving picks it: e.g. a middle
-- click at (700, 500) with row 2 selected puts the panel's top-left at
-- (660, 410), that row's middle at the pointer. Moved in by whatever would
-- cross the screen's edge (a click near an edge), which takes the row off
-- the pointer by as much. Seen only once the page has painted the rows, so an
-- opening never flashes the last one's (see the top of this file).
function Panel:show(handle, rows, opts)
  if not self.ready then
    fail("its page is still loading (Hammerspoon just reloaded?): try again in a moment")
  end
  if #rows == 0 then
    fail("nothing to pick from: no rows")
  end
  -- Not hs.screen.find(point): a point there is a place in the screens'
  -- arrangement ({0, 0} the primary), not a position on them.
  local at = hs.geometry.point(opts.at.x, opts.at.y)
  local screen
  for _, s in ipairs(hs.screen.allScreens()) do
    if at:inside(s:fullFrame()) then
      screen = s
    end
  end
  if not screen then
    fail(string.format("no screen at (%.0f, %.0f)", opts.at.x, opts.at.y))
  end
  local bounds = screen:frame()
  local w = math.floor(bounds.w * WIDTH_SHARE)
  local h = 2 * SIZES.pad + math.min(#rows, MAX_ROWS) * SIZES.row
  local frame
  if opts.centered then
    frame = {
      x = bounds.x + math.floor((bounds.w - w) / 2),
      y = bounds.y + math.floor((bounds.h - h) / 2),
      w = w,
      h = h,
    }
  else
    local rowMiddle = SIZES.pad + (opts.selected - 0.5) * SIZES.row
    frame = {
      x = clamp(opts.at.x - POINTER_INSET, bounds.x, bounds.x + bounds.w - w),
      y = clamp(opts.at.y - rowMiddle, bounds.y, bounds.y + bounds.h - h),
      w = w,
      h = h,
    }
  end

  if self.revealTimer then
    self.revealTimer:stop()
    self.revealTimer = nil
  end
  if self.open and self.owner and self.owner ~= handle then
    local replaced = self.owner
    self.owner = nil
    self.open = false
    log("replaced open picker with another caller")
    guarded(replaced.onCancel)
  end

  self.renderSeq = self.renderSeq + 1
  local seq = self.renderSeq

  -- JSON is a JavaScript literal: the rows reach the page as data, and it
  -- sets them as text only (picker.html).
  local data = {
    rows = rows,
    selected = opts.selected - 1,
    light = hs.host.interfaceStyle() ~= "Dark",
    sizes = SIZES,
  }
  self.view:evaluateJavaScript(
    "render(" .. hs.json.encode(data) .. ")",
    wrap(function(result, err)
      if seq ~= self.renderSeq then
        return
      end
      -- An error table comes either way; code 0 is none (checked 2026-10-20).
      if err and err.code ~= 0 then
        fail("the page failed to render the rows: " .. hs.inspect(err))
      end
      if result ~= #rows then
        fail(string.format("the page rendered %s rows of %d", tostring(result), #rows))
      end
      -- The app to give the keyboard back to; not Hammerspoon itself, when
      -- the picker is shown again while up.
      local front = hs.application.frontmostApplication()
      if front and front:bundleID() ~= hs.processInfo.bundleID then
        self.previous = front
      end
      if self.revealTimer then
        self.revealTimer:stop()
        self.revealTimer = nil
      end
      self.opening = self.opening + 1
      local opening = self.opening
      self.owner = handle
      self.view:frame(frame)
      self.view:alpha(0)
      hs.focus()
      self.view:show()
      self.open = true
      self.view:evaluateJavaScript(string.format("whenPainted(%d)", opening))

      -- Kept in self so the timer is not garbage-collected first. close()
      -- comes before fail(), which raises, and gives the keyboard back.
      self.revealTimer = hs.timer.doAfter(
        REVEAL_SECONDS,
        wrap(function()
          local _, owner = self:close("never painted", true)
          if owner then
            owner.onCancel()
          end
          fail(string.format("the page did not paint within %d s: nothing to see, so closed", REVEAL_SECONDS))
        end)
      )
      log(
        "shown: %d rows at (%.0f, %.0f), %.0fx%.0f, row %d selected; in front before: %s",
        #rows,
        frame.x,
        frame.y,
        w,
        h,
        opts.selected,
        self.previous and self.previous:bundleID() or "none"
      )
    end)
  )
end

function Handle:show(rows, opts)
  if not shared then
    fail("picker panel has been deleted")
  end
  shared:show(self, rows, opts)
end

function Handle:delete()
  if shared and shared.open and shared.owner == self then
    shared:close("deleted", false)
  end
end

return M
