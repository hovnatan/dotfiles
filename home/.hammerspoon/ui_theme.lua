-- Shared typography scale and color palettes for Hammerspoon UI surfaces
-- (hud.lua, picker.lua, toast.lua, menubar_pill.lua, mic_mute.lua,
-- eye_breaks_draw.lua).
--
-- Change BASE_FONT here to scale fonts and layout proportions together across
-- HUD, Picker, Toast, and Edge tab. Pure Lua at require time so unit tests
-- stay stub-free.
local M = {}

-- Primary row-title font size in px/pt. Everything else scales proportionally
-- from BASE_FONT / 15.5 (1.0 at 15.5).
local BASE_FONT = 15.5

local SCALE = BASE_FONT / 15.5

local function px(n)
  return math.floor(n * SCALE + 0.5)
end

local function pt(n)
  return math.floor(n * SCALE * 2 + 0.5) / 2
end

-- Named type scale shared across surfaces (0.5 pt precision).
M.font = {
  toast = pt(16),
  title = pt(15.5),
  heading = pt(15),
  tile = pt(14.5),
  body = pt(14),
  desc = pt(13.5),
  detail = pt(13),
  tag = pt(12.5),
  sub = pt(12),
  micro = pt(11.5),
  inline = pt(10.5),
}

-- HUD layout and typography CSS variables (px).
M.hud = {
  paneW = px(540),
  sizes = {
    ["shell-border"] = 2,
    ["shell-pad"] = 10,
    ["rail-w"] = px(236),
    gap = 10,
    ["pane-border"] = 1,
    header = px(40),
    ["body-pad"] = 6,
    row = px(56),
    ["pane-h"] = px(502),
    icon = px(32),
    ["tag-max-w"] = px(172),
    ["sc-keys-w"] = px(128),
  },
}
for name, size in pairs(M.font) do
  M.hud.sizes["font-" .. name] = size
end

-- Picker layout and typography CSS variables (px), aligned with HUD rows.
M.picker = {
  sizes = {
    ["shell-border"] = M.hud.sizes["shell-border"],
    pad = 6,
    row = M.hud.sizes.row,
    title = M.font.title,
    detail = M.font.detail,
  },
}

-- Toast typography and geometry (pt/px).
M.toast = {
  textSize = M.font.toast,
  padding = px(14),
  radius = 12,
  strokeWidth = 2,
}

-- Eye-break Edge tab typography and geometry (pt/px).
M.edgeTab = {
  w = px(76),
  h = px(30),
  pad = 6,
  radius = 8,
  text = M.font.tile,
  idleText = M.font.sub,
  idleH = px(15),
}

-- Opaque HUD palettes (dark and light). Keys match the CSS custom properties
-- in hud.css and picker.html, and toast.lua's tones.
local PALETTES = {
  dark = {
    ["shell-bg"] = "#181614",
    ["shell-edge"] = "#5a534b",
    bg = "#221f1c",
    surface = "#302c28",
    selected = "#3f3933",
    ["selected-surface"] = "#4c453e",
    ["selected-border"] = "#635a51",
    ["tile-selected"] = "#302c28",
    border = "#413b35",
    mark = "#eb8f59",
    ["mark-bg"] = "#442c1e",
    amber = "#dfb262",
    fg = "#f4efe6",
    sub = "#aba297",
    ["selected-sub"] = "#c4bbb0",
    green = "#7eb87a",
    ["green-bg"] = "#243825",
    red = "#e67c70",
    ["red-bg"] = "#452521",
    purple = "#c494ce",
    ["purple-bg"] = "#3b2c3f",
    teal = "#6eb8a6",
    ["teal-bg"] = "#233a34",
    ["amber-bg"] = "#42341d",
    ["tag-bg"] = "#302c28",
  },
  light = {
    ["shell-bg"] = "#e2dcd1",
    ["shell-edge"] = "#a89e8f",
    bg = "#f1ece3",
    surface = "#f9f6f0",
    selected = "#fffdf9",
    ["selected-surface"] = "#ebe5dc",
    ["selected-border"] = "#cdc4b6",
    ["tile-selected"] = "#f1ece3",
    border = "#d5cdc0",
    mark = "#ad4920",
    ["mark-bg"] = "#f4e5da",
    amber = "#7d550e",
    fg = "#24201c",
    sub = "#615a50",
    ["selected-sub"] = "#544e45",
    green = "#306e37",
    ["green-bg"] = "#dfeadd",
    red = "#a83428",
    ["red-bg"] = "#efdcd7",
    purple = "#79428c",
    ["purple-bg"] = "#e8dde9",
    teal = "#1f685a",
    ["teal-bg"] = "#d7e6e0",
    ["amber-bg"] = "#efe2c6",
    ["tag-bg"] = "#e2dcd1",
  },
}

-- Filled pill colors for Menu-bar pills (menubar_pill.lua, mic_mute.lua,
-- eye_breaks.lua) and the Edge tab (eye_breaks_draw.lua): cream text over a
-- solid warm tone that reads on both light and dark menu bars.
M.pill = {
  text = PALETTES.dark.fg,
  alpha = 0.92,
  fills = {
    muted = "#6b6258",
    red = "#b53c30",
    purple = "#78408a",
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

return M
