-- Toasts (GLOSSARY.md): hs.alert messages drawn from ui_theme.lua's palettes
-- and sizes, so they match the HUD.
local uiTheme = require("ui_theme")

local M = {}

-- A tone is the palette colour of the toast's border.
local TONE_KEYS = {
  edge = "shell-edge",
  accent = "mark",
  red = "red",
  green = "green",
}

local function frontTheme()
  local front = hs.application.frontmostApplication()
  return uiTheme.themeFor(front and front:bundleID())
end

local function style(opts)
  local p = uiTheme.palette(opts.theme or frontTheme(), uiTheme.appearance())
  local tone = opts.tone or "edge"
  local strokeKey = TONE_KEYS[tone] or error("toast: unknown tone: " .. tostring(tone))
  local cfg = uiTheme.toast
  return {
    fillColor = { hex = p["shell-bg"] },
    strokeColor = { hex = p[strokeKey] },
    strokeWidth = cfg.strokeWidth,
    textColor = { hex = p.fg },
    textFont = ".AppleSystemUIFont",
    textSize = cfg.textSize,
    radius = cfg.radius,
    padding = cfg.padding,
    fadeInDuration = opts.fadeIn or 0.08,
    fadeOutDuration = 0.12,
  }
end

-- Shows `msg` and returns the id close() takes.
-- opts: { theme = "gruvbox"|"neutral" (default: that of the app in front),
--         tone = "edge"|"accent"|"red"|"green" (default "edge"),
--         screen = <hs.screen> (default: the main one),
--         seconds = <on screen; hs.alert's 2 if nil>, fadeIn = <seconds> }
function M.show(msg, opts)
  opts = opts or {}
  -- The screen is always passed: hs.alert.show reads its optional arguments
  -- up to the first nil, so with none `seconds` would be dropped.
  return hs.alert.show(msg, style(opts), opts.screen or hs.screen.mainScreen(), opts.seconds)
end

function M.close(id)
  hs.alert.closeSpecific(id)
end

return M
