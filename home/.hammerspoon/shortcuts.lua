-- Option+/ toggles a centered overlay showing every active Hammerspoon
-- shortcut and trigger (shortcuts_registry.lua + live hs.hotkey.getHotkeys()).
--
--   Option+/ (closed) --> render(groups) into shortcuts.html, centered on the
--                         active screen, sized to the page's content height
--   Option+/ (open)   --> hide, reactivate the app that was in front
--   Esc / q / click hint --> hide, reactivate the app that was in front
--   focus lost (click elsewhere, Cmd-Tab) --> hide, leave the new app in front
--
-- The panel lifecycle is panel.lua's.
local panel = require("panel")
local registry = require("shortcuts_registry")

local M = {}

local MOD, KEY = { "alt" }, "/"
local PANEL_WIDTH = 520
local MAX_HEIGHT_SHARE = 0.85

local log
log, M.logDir = require("event_log").new("shortcuts", { console = false })
local fail, guarded = require("failure").new("shortcuts", log)

local view
view = panel.new({
  name = "shortcuts",
  log = log,
  fail = fail,
  guarded = guarded,
  handlers = {
    close = function()
      view:close("dismissed", true)
    end,
  },
})

local function targetScreen()
  local win = hs.window.focusedWindow()
  local s = win and win:screen()
  return s or panel.screenAt(hs.mouse.absolutePosition()) or hs.screen.primaryScreen()
end

function M.show()
  local groups = registry.list()
  local total = 0
  for _, g in ipairs(groups) do
    total = total + #g.items
  end
  if total == 0 then
    fail("no shortcuts registered or active")
  end

  local bounds = targetScreen():frame()
  local w = math.min(PANEL_WIDTH, math.floor(bounds.w * 0.9))
  local maxH = math.floor(bounds.h * MAX_HEIGHT_SHARE)
  local data = {
    groups = groups,
    light = hs.host.interfaceStyle() ~= "Dark",
    toggleHint = "Esc or " .. registry.formatCombo(MOD, KEY) .. " to close",
  }
  -- Laid out at its final width first, so the height it measures holds.
  view:show(data, function(result)
    if type(result) ~= "table" or result.count ~= total or type(result.height) ~= "number" or result.height <= 0 then
      fail(string.format("unexpected render result for %d items: %s", total, hs.inspect(result)))
    end
    local frame = panel.centered(bounds, w, math.min(math.ceil(result.height), maxH))
    return frame, string.format("%d shortcuts in %d groups", total, #groups)
  end, { x = bounds.x, y = bounds.y, w = w, h = maxH })
end

function M.hide()
  if view.open then
    view:close("toggled off", true)
  end
end

function M.toggle()
  if view.open then
    M.hide()
  else
    M.show()
  end
end

function M.isOpen()
  return view.open
end

M.hotkey = registry.bind(MOD, KEY, { id = "shortcuts", group = "Global", desc = "Show shortcuts" }, function()
  guarded(M.toggle)
end) or fail("could not bind " .. registry.formatCombo(MOD, KEY) .. ": something else holds that shortcut")

return M
