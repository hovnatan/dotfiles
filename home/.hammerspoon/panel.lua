-- A panel of our own page that holds the keyboard while up: the webview
-- lifecycle under picker.lua and hud.lua. The caller
-- brings the page (<name>.html), what its messages mean, and where the panel
-- goes; this module does the rest:
--
--   local p = panel.new({ name = "picker", radius = 12, log = log,
--                         fail = fail, guarded = guarded,
--                         handlers = { pick = fn(body) } })
--   p:show(data, frame, check)  check(render's result) --> log detail
--
--   show --sized and placed at `frame`; render(data)--> page --result-->
--        check(); Hammerspoon activated, panel shown fully transparent
--   page --"painted" (two animation frames on)--> made opaque; none within
--        REVEAL_SECONDS --> closed, the keyboard given back, onDismiss(),
--        alerted
--   page --any other action--> handlers[action](body); one after closing (a
--        click as it lost focus) is dropped: the close already answered
--   panel loses the keyboard (a click elsewhere, Cmd-Tab) --> closed,
--        onDismiss(); nothing reactivated, the user went somewhere
--   Hammerspoon reloads or quits with it up --> closed, the keyboard given
--        back: a reload would leave Hammerspoon in front with no window
--   closed, by any of these or by the caller --> onClose()
--
-- Hammerspoon is the active app while a panel is up, as hs.chooser does. A
-- pick does not reactivate the app before (pick(), below): what was picked
-- comes forward, and an activation first would land on the window that was
-- in front, for as long as the switch takes. Not a nonactivating panel,
-- which takes the keys with the other app left in front: that app never
-- learns it lost the keyboard, so hiding the panel does not give it back,
-- and the window picked came forward with no keys reaching it (tried
-- 2026-10-20).
--
-- A webview's first load is about 100 ms (its WebKit process starting), an
-- update after that about 8 ms (2026-10-20), so the page is loaded once, in
-- new(), and kept hidden between openings.
--
-- Shown transparent because a hidden page does not paint: render() changes its
-- content, but the window still holds the last opening's frame, and showing it
-- flashed those rows, in their old order, in 3 of 5 openings (2026-11-06). Made
-- opaque once the page has painted, 38 to 69 ms after showing, none of 5 did.
local M = {}

local Panel = {}
Panel.__index = Panel

-- A transparent panel holds the keyboard unseen, so a page that never says it
-- painted must not leave it there. Over ten times the slowest measured.
local REVEAL_SECONDS = 1

-- Hides the panel; with `giveBack`, the app in front before it (show) is
-- activated again, so its window has the keyboard. Without it something else
-- has to take the keyboard (a window picked, the app clicked on): the panel
-- hidden leaves Hammerspoon in front with no window. Returns that app.
local function hide(self, why, giveBack)
  self.open = false
  self.renderSeq = self.renderSeq + 1
  self:stopReveal()
  if self.view then
    self.backdrop:hide()
    self.view:hide()
  end
  local previous = self.previous
  self.previous = nil
  if giveBack and previous then
    previous:activate()
  end
  self.log("closed: %s%s", why, giveBack and previous and (", back to " .. tostring(previous:bundleID())) or "")
  self.onClose()
  return previous
end

-- The screen `point` is on, or nil. Not hs.screen.find(point): a point there
-- is a place in the screens' arrangement ({0, 0} the primary), not a
-- position on them.
function M.screenAt(point)
  local at = hs.geometry.point(point.x, point.y)
  for _, s in ipairs(hs.screen.allScreens()) do
    if at:inside(s:fullFrame()) then
      return s
    end
  end
  return nil
end

-- The screen a panel opened by key goes on: the focused window's, else the
-- pointer's.
function M.focusedScreen()
  local win = hs.window.focusedWindow()
  return win and win:screen() or M.screenAt(hs.mouse.absolutePosition()) or hs.screen.primaryScreen()
end

function M.centered(bounds, w, h)
  return {
    x = bounds.x + math.floor((bounds.w - w) / 2),
    y = bounds.y + math.floor((bounds.h - h) / 2),
    w = w,
    h = h,
  }
end

function M.new(opts)
  local radius = assert(opts.radius, "panel.new: radius is required")
  local self = setmetatable({
    name = assert(opts.name, "panel.new: name is required"),
    log = assert(opts.log, "panel.new: log is required"),
    fail = assert(opts.fail, "panel.new: fail is required"),
    guarded = assert(opts.guarded, "panel.new: guarded is required"),
    handlers = assert(opts.handlers, "panel.new: handlers is required"),
    onDismiss = opts.onDismiss or function() end,
    onClose = opts.onClose or function() end,
    ready = false,
    open = false,
    -- Which opening this is, so a "painted" from an earlier one is told apart.
    opening = 0,
    -- Which show() call is current, so an overlapping render() callback is dropped.
    renderSeq = 0,
  }, Panel)
  local log, fail = self.log, self.fail

  -- The webview's callbacks, whose errors would go to the Console only.
  local function wrap(fn)
    return function(...)
      self.guarded(fn, ...)
    end
  end
  self.wrap = wrap

  local page = hs.configdir .. "/" .. self.name .. ".html"
  local file = io.open(page)
  if not file then
    fail("cannot read " .. page)
  end
  local html = file:read("a")
  file:close()
  -- The webview is handed the page as a string, with no folder to load from,
  -- so a stylesheet or script beside it is put in its tag's place.
  for _, sidecar in ipairs({
    { tag = '<link rel="stylesheet" href="([%w_.-]+)" />', stray = "<link[^>]*>", inline = "style" },
    { tag = '<script src="([%w_.-]+)"></script>', stray = "<script[^>]*src=[^>]*>", inline = "script" },
  }) do
    html = html:gsub(sidecar.tag, function(name)
      local path = hs.configdir .. "/" .. name
      local beside = io.open(path)
      if not beside then
        fail("cannot read " .. path .. ", which " .. page .. " names")
      end
      local text = beside:read("a")
      beside:close()
      return string.format("<%s>\n%s</%s>", sidecar.inline, text, sidecar.inline)
    end)
    local stray = html:match(sidecar.stray)
    if stray then
      fail(
        string.format(
          "%s has %s, which the webview cannot load: write it %s, the file beside the page",
          page,
          stray,
          (sidecar.tag:gsub("%b()", "<file>"))
        )
      )
    end
  end

  -- What the page sends (window.webkit.messageHandlers.<name>).
  local content = hs.webview.usercontent.new(self.name)
  content:setCallback(wrap(function(message)
    self:received(message.body)
  end))
  content:injectScript({
    source = "document.addEventListener('contextmenu', (e) => e.preventDefault(), true);",
    mainFrame = true,
    injectionTime = "documentStart",
  })

  -- Above other windows and on the Space in front, a full-screen app's
  -- included (as hs.chooser is); borderless and transparent, its fill, rim
  -- and shadow those of the glass backdrop under it (panel_glass.m), rounded
  -- to `opts.radius`, which the page rounds its own corners to as well.
  local behaviors = hs.drawing.windowBehaviors
  self.view = hs.webview
    .new({ x = 0, y = 0, w = 1, h = 1 }, {}, content)
    :windowStyle({ "borderless" })
    :allowTextEntry(true)
    :transparent(true)
    :shadow(false)
    :level(hs.drawing.windowLevels.popUpMenu)
    :behavior(behaviors.moveToActiveSpace + behaviors.fullScreenAuxiliary)
    :navigationCallback(wrap(function(action, _, _, err)
      if action == "didFinishNavigation" then
        self.ready = true
        log("page loaded")
      elseif action == "didFailNavigation" or action == "didFailProvisionalNavigation" then
        fail(string.format("%s did not load: %s", page, hs.inspect(err)))
      end
    end))
    :windowCallback(wrap(function(action, _, focused)
      if action == "focusChange" and not focused and self.open then
        hide(self, "lost the keyboard", false)
        self.onDismiss()
      end
    end))
  local ok, panelGlass = pcall(require, "panel_glass")
  if not ok then
    fail(
      string.format(
        "panel_glass is not built (%s); run ~/.dotfiles/scripts/macos/build_panel_glass.sh",
        tostring(panelGlass)
      )
    )
  end
  self.backdrop = panelGlass.attach(self.view, radius)
  self.view:html(html)

  -- Delete the webview (and its backdrop first) on reload/exit so neither is
  -- left to GC after the new config has loaded.
  local view = self.view
  require("shutdown").add(function()
    if opts.onShutdown then
      opts.onShutdown()
    end
    if self.open then
      self:close("shutdown")
    end
    self:stopReveal()
    if self.view == view then
      self.backdrop:delete()
      self.backdrop = nil
      self.view = nil
      view:delete()
    end
  end)

  return self
end

function Panel:stopReveal()
  if self.revealTimer then
    self.revealTimer:stop()
    self.revealTimer = nil
  end
end

-- A message from the page: { action = "painted", opening = 3 }, or one of
-- the caller's handlers'.
function Panel:received(body)
  local action = type(body) == "table" and body.action
  if action ~= "painted" and not self.handlers[action] then
    self.fail("the page sent a message this module does not know: " .. hs.inspect(body))
  end
  if not self.open then
    self.log("%s after closing: dropped", action)
    return
  end
  if action == "painted" then
    self:reveal(body.opening)
  else
    self.handlers[action](body)
  end
end

-- Makes the panel opaque, its page having painted `opening`. An earlier
-- opening's word says nothing of what is up now.
function Panel:reveal(opening)
  if opening ~= self.opening then
    self.log("painted opening %s, up is %d: dropped", tostring(opening), self.opening)
    return
  end
  self:stopReveal()
  self.backdrop:alpha(1)
  self.view:alpha(1)
  self.log("painted: opening %d revealed", opening)
end

-- Hides the panel and gives the keyboard back to the app in front before it
-- (show): Esc leaves things as they were.
function Panel:close(why)
  hide(self, why, true)
end

-- The app the user has in front: while the panel is up that is Hammerspoon
-- to macOS, and the app the panel is up over to the user.
function Panel:appInFront()
  return self.open and self.previous or hs.application.frontmostApplication()
end

-- Closes for a pick and runs `fn(...)`, which brings forward what was
-- picked; if it raises, nothing came forward, so the keyboard goes back to
-- the app in front before. Returns whether it came forward.
function Panel:pick(why, fn, ...)
  local previous = hide(self, why, false)
  local ok = self.guarded(fn, ...)
  if not ok and previous then
    self.log("pick failed: back to %s", tostring(previous:bundleID()))
    previous:activate()
  end
  return ok
end

-- Calls the page's function `fn` with `...`, which reach it as data (JSON),
-- as render()'s does.
function Panel:call(fn, ...)
  local fail = self.fail
  if not self.view then
    fail(self.name .. " panel has been deleted")
  end
  local call = select("#", ...) == 0 and (fn .. "()") or string.format("%s(...%s)", fn, hs.json.encode({ ... }))
  self.view:evaluateJavaScript(
    call,
    self.wrap(function(_, err)
      if err and err.code ~= 0 then
        fail(string.format("the page failed to run %s: %s", fn, hs.inspect(err)))
      end
    end)
  )
end

-- Places the panel at `frame`, renders `data` in it (JSON is a JavaScript
-- literal: it reaches the page as data), then shows it; `check(result)` raises
-- unless render() returned what it should, and gives a detail for the log
-- line. Placed first because the page lays out in the frame its view has:
-- rendered in the 1x1 view of the first opening after a load, the selected
-- row's scrollIntoView() left the list scrolled past its first rows in the
-- real frame (measured 2026-12-01: scrollTop 107 against 0). Seen only once
-- the page has painted, so an opening never flashes the last one's (see the
-- top of this file).
function Panel:show(data, frame, check)
  local fail = self.fail
  if not self.view then
    fail(self.name .. " panel has been deleted")
  end
  if not self.ready then
    fail("its page is still loading (Hammerspoon just reloaded?): try again in a moment")
  end
  self:stopReveal()
  self.renderSeq = self.renderSeq + 1
  local seq = self.renderSeq
  self.view:frame(frame)
  if self.open then
    self.backdrop:syncFrame()
  end

  self.view:evaluateJavaScript(
    "render(" .. hs.json.encode(data) .. ")",
    self.wrap(function(result, err)
      if seq ~= self.renderSeq then
        return
      end
      -- An error table comes either way; code 0 is none (checked 2026-10-20).
      if err and err.code ~= 0 then
        fail("the page failed to render: " .. hs.inspect(err))
      end
      local detail = check(result)
      -- The app to give the keyboard back to; not Hammerspoon itself, when
      -- the panel is shown again while up.
      local front = hs.application.frontmostApplication()
      if front and front:bundleID() ~= hs.processInfo.bundleID then
        self.previous = front
      end
      self:stopReveal()
      self.opening = self.opening + 1
      local opening = self.opening
      self.view:alpha(0)
      self.backdrop:alpha(0)
      hs.focus()
      self.view:show()
      self.backdrop:show()
      self.open = true
      self.view:evaluateJavaScript(string.format("whenPainted(%d)", opening))

      -- Kept in self so the timer is not garbage-collected first. close()
      -- comes before fail(), which raises, and gives the keyboard back.
      self.revealTimer = hs.timer.doAfter(
        REVEAL_SECONDS,
        self.wrap(function()
          self:close("never painted")
          self.onDismiss()
          fail(string.format("the page did not paint within %d s: nothing to see, so closed", REVEAL_SECONDS))
        end)
      )
      self.log(
        "shown: %s at (%.0f, %.0f), %.0fx%.0f; in front before: %s",
        detail,
        frame.x,
        frame.y,
        frame.w,
        frame.h,
        self.previous and self.previous:bundleID() or "none"
      )
    end)
  )
end

return M
