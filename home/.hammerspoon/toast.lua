-- Toasts (GLOSSARY.md): hs.alert messages drawn from ui_theme.lua's palette
-- and sizes, so they match the HUD.
local uiTheme = require("ui_theme")

local M = {}

-- A tone sets both the toast's tinted fill and its border so status flashes
-- (e.g. "Mic live" vs "Mic muted") read differently in peripheral vision while
-- keeping primary `fg` text legible on multi-word messages.
local TONES = {
  edge = { fill = "shell-bg", stroke = "shell-edge" },
  accent = { fill = "mark-bg", stroke = "mark" },
  amber = { fill = "amber-bg", stroke = "amber" },
  red = { fill = "red-bg", stroke = "red" },
  green = { fill = "green-bg", stroke = "green" },
}

local function style(opts)
  local p = uiTheme.palette(uiTheme.appearance())
  local tone = opts.tone or "edge"
  local colors = TONES[tone] or error("toast: unknown tone: " .. tostring(tone))
  local cfg = uiTheme.toast
  return {
    fillColor = { hex = p[colors.fill] },
    strokeColor = { hex = p[colors.stroke] },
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
-- opts: { tone = "edge"|"accent"|"amber"|"red"|"green" (default "edge"),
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
