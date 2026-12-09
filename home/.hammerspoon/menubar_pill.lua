-- Menu-bar pill image helper shared by eye_breaks.lua and mic_mute.lua.
-- A menu-bar title has no background of its own to colour, so a pill is drawn
-- into a temporary canvas in the menu bar's own font and returned as an image.
local uiTheme = require("ui_theme")

local M = {}

local PILL_H, PILL_PAD, PILL_RADIUS = 18, 6, 5

function M.render(title, color)
  local text = hs.styledtext.new(title, {
    font = hs.styledtext.defaultFonts.menuBar,
    color = { hex = uiTheme.pill.text },
    paragraphStyle = { alignment = "center" },
  })
  local canvas = hs.canvas.new({ x = 0, y = 0, w = 1, h = PILL_H })
  local size = canvas:minimumTextSize(text)
  local w = math.ceil(size.w) + 2 * PILL_PAD
  canvas:size({ w = w, h = PILL_H })
  canvas[1] = {
    type = "rectangle",
    action = "fill",
    fillColor = color,
    roundedRectRadii = { xRadius = PILL_RADIUS, yRadius = PILL_RADIUS },
  }
  -- Half a point above the middle so the odd pixel on 2x screens sits below
  -- the 13 pt menu-bar font in an 18 pt pill (checked 2026-11-17).
  local y = (PILL_H - size.h) / 2 - 0.5
  canvas[2] = { type = "text", text = text, frame = { x = 0, y = y, w = w, h = size.h } }
  local image = canvas:imageFromCanvas()
  canvas:delete()
  return image
end

return M
