-- Sizes and color palettes for Hammerspoon UI surfaces (hud.lua, picker.lua,
-- toast.lua, menubar_pill.lua, mic_mute.lua, eye_breaks_draw.lua). Pure Lua
-- at require time so unit tests stay stub-free.
local M = {}

-- HUD layout and typography CSS variables (px): 17 pt row titles and header/
-- search with 15 pt second-line metadata (matching macOS Spotlight's results),
-- 44 px icon canvases (a ~35 pt visible shape after macOS icon padding),
-- 0.5 px Retina hairline borders, and HUD_ROWS whole rows.
local HUD_ROWS = 8
M.hud = {
  paneW = 596,
  -- A Tile's SF Symbol, in points: about its title's size, inside tile-icon.
  symbolPt = 17,
  -- A Row's trailing state symbol, in points, inside row-status.
  statusSymbolPt = 15,
  sizes = {
    ["font-title"] = 17,
    ["font-heading"] = 17,
    ["font-tile"] = 16,
    ["font-body"] = 15.5,
    ["font-desc"] = 15,
    ["font-detail"] = 15,
    ["font-tag"] = 13.5,
    ["font-sub"] = 13,
    ["font-micro"] = 12.5,
    ["shell-border"] = 0.5,
    ["shell-pad"] = 10,
    ["tile-radius"] = 10,
    ["rail-w"] = 298,
    gap = 10,
    header = 44,
    ["body-pad"] = 6,
    tile = 54,
    row = 60,
    icon = 44,
    emblem = 11,
    ["emblem-gap"] = 3,
    ["font-emblem"] = 9,
    ["tile-icon"] = 28,
    ["row-status"] = 24,
    ["tag-max-w"] = 188,
    ["sc-keys-w"] = 160,
  },
}
-- The shape macOS draws an app icon in: 100/1024 in from each edge of its
-- canvas, with corners of 185/1024 (measured on app_icons.swift's output,
-- macOS 27.2). It cuts the ends of an Emblem's band.
M.hud.sizes["icon-inset"] = M.hud.sizes.icon * 100 / 1024
M.hud.sizes["icon-corner"] = M.hud.sizes.icon * 185 / 1024
M.hud.sizes["pane-h"] = M.hud.sizes.header + 2 * M.hud.sizes["body-pad"] + HUD_ROWS * M.hud.sizes.row
-- Concentric with the Tile in its corner: the Tile's radius plus its inset.
M.hud.sizes["shell-radius"] = M.hud.sizes["tile-radius"] + M.hud.sizes["shell-pad"] + M.hud.sizes["shell-border"]

-- Picker layout and typography CSS variables (px).
M.picker = {
  sizes = {
    pad = 6,
    row = 56,
    ["row-radius"] = 8,
    title = 15.5,
    detail = 13,
  },
}
-- Concentric with the Row in its corner, as the HUD's is with its Tile.
M.picker.sizes["shell-radius"] = M.picker.sizes["row-radius"] + M.picker.sizes.pad

-- Toast typography and geometry (pt/px).
M.toast = {
  textSize = 16,
  padding = 14,
  radius = 12,
  strokeWidth = 2,
}

-- Eye-break Edge tab typography and geometry (pt/px).
M.edgeTab = {
  w = 76,
  h = 30,
  pad = 6,
  radius = 8,
  text = 14.5,
  idleText = 12,
  idleH = 15,
}

-- Spotlight-inspired neutral palettes (dark and light): the CSS custom
-- properties of hud.css and picker.html, whose text is in the system's label
-- colors and not from here, and toast.lua's tones. surface, sub and meta are
-- the break screen's, which is dark in either appearance
-- (eye_breaks_draw.lua), so the dark palette alone has them.
local PALETTES = {
  dark = {
    ["shell-bg"] = "#222224",
    ["shell-edge"] = "#626266",
    surface = "#3e3e40",
    ["selected-fg"] = "#ffffff",
    border = "#444447",
    mark = "#85caff",
    ["mark-bg"] = "#1c3550",
    amber = "#f2b963",
    fg = "#ffffff",
    sub = "#c4c4c9",
    meta = "#777777",
    green = "#4cd964",
    ["green-bg"] = "#1b3822",
    red = "#ff6961",
    ["red-bg"] = "#471f1e",
    purple = "#d48cff",
    ["purple-bg"] = "#392245",
    ["amber-bg"] = "#3c2e19",
  },
  light = {
    ["shell-bg"] = "#efefef",
    ["shell-edge"] = "#aeaeae",
    ["selected-fg"] = "#ffffff",
    border = "#dcdcdc",
    mark = "#0062cc",
    ["mark-bg"] = "#e2eeff",
    amber = "#8f4f00",
    fg = "#333333",
    green = "#1f7a34",
    ["green-bg"] = "#dff6e5",
    red = "#c42b23",
    ["red-bg"] = "#fde5e4",
    purple = "#6639b7",
    ["purple-bg"] = "#ebe6fc",
    ["amber-bg"] = "#fcead2",
  },
}

-- Filled pill colors for Menu-bar pills (menubar_pill.lua, mic_mute.lua,
-- eye_breaks.lua) and the Edge tab (eye_breaks_draw.lua): white text over a
-- solid tone that reads on both light and dark menu bars.
M.pill = {
  text = PALETTES.dark.fg,
  alpha = 0.92,
  fills = {
    muted = "#636366",
    red = "#c43129",
    purple = "#7e3b9e",
  },
}

function M.pillFill(tone)
  local hex = M.pill.fills[tone] or error("ui_theme: unknown pill tone: " .. tostring(tone))
  return { hex = hex, alpha = M.pill.alpha }
end

function M.appearance()
  -- "Dark" in dark mode, nil in light mode
  return hs.host.interfaceStyle() == "Dark" and "dark" or "light"
end

function M.palette(appearance)
  return PALETTES[appearance] or error("ui_theme: unknown appearance: " .. tostring(appearance))
end

-- Black or white, whichever stands out more on the color `hex` ("#rrggbb").
function M.inkOn(hex)
  if type(hex) ~= "string" or not hex:match("^#%x%x%x%x%x%x$") then
    error("ui_theme: not a color written #rrggbb: " .. tostring(hex))
  end
  local luminance, weights = 0, { 0.2126, 0.7152, 0.0722 }
  local i = 0
  for channel in hex:gmatch("%x%x") do
    i = i + 1
    local c = tonumber(channel, 16) / 255
    luminance = luminance + weights[i] * (c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4)
  end
  -- Where a color's contrast with black equals its contrast with white.
  return luminance > 0.179 and "#000000" or "#ffffff"
end

return M
