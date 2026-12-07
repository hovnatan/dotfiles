-- Shared typography scale and color palettes for Hammerspoon UI surfaces
-- (hud.lua, picker.lua, toast.lua, eye_breaks_draw.lua).
--
-- Change BASE_FONT here to scale fonts and layout proportions together across
-- HUD, Picker, Toast, and Edge tab. Pure Lua at require time so unit tests
-- stay stub-free.
local ghostty = require("ghostty")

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

-- Opaque HUD palettes. Keys match the CSS custom properties in hud.css and
-- picker.html.
local PALETTES = {
  gruvbox = {
    dark = {
      ["shell-bg"] = "#1d2021",
      ["shell-edge"] = "#665c54",
      bg = "#282828",
      surface = "#3c3836",
      selected = "#504945",
      ["tile-selected"] = "#32302f",
      border = "#504945",
      mark = "#d79921",
      amber = "#d79921",
      fg = "#ebdbb2",
      sub = "#a89984",
      green = "#98971a",
      red = "#cc241d",
      ["red-bg"] = "#532725",
      purple = "#b16286",
      ["purple-bg"] = "#4c3740",
      teal = "#8ec07c",
      ["teal-bg"] = "#374438",
      ["amber-bg"] = "#4f4126",
      ["tag-bg"] = "#3c3836",
    },
    light = {
      ["shell-bg"] = "#d5c4a1",
      ["shell-edge"] = "#a89984",
      bg = "#ebdbb2",
      surface = "#f2e5bc",
      selected = "#fbf1c7",
      ["tile-selected"] = "#ebdbb2",
      border = "#bdae93",
      mark = "#b57614",
      amber = "#b57614",
      fg = "#3c3836",
      sub = "#504945",
      green = "#79740e",
      red = "#9d0006",
      ["red-bg"] = "#dfb896",
      purple = "#8f3f71",
      ["purple-bg"] = "#dcc2a8",
      teal = "#427b58",
      ["teal-bg"] = "#d0cca4",
      ["amber-bg"] = "#e2cb99",
      ["tag-bg"] = "#d5c4a1",
    },
  },
  neutral = {
    dark = {
      ["shell-bg"] = "#181614",
      ["shell-edge"] = "#5a534b",
      bg = "#221f1c",
      surface = "#302c28",
      selected = "#3f3933",
      ["tile-selected"] = "#302c28",
      border = "#413b35",
      mark = "#eb8f59",
      amber = "#f0a840",
      fg = "#f4efe6",
      sub = "#a89f94",
      green = "#52c46c",
      red = "#f56e62",
      ["red-bg"] = "#4a2520",
      purple = "#cc87ed",
      ["purple-bg"] = "#3e2b46",
      teal = "#5bc0be",
      ["teal-bg"] = "#253e3d",
      ["amber-bg"] = "#4a361a",
      ["tag-bg"] = "#302c28",
    },
    light = {
      ["shell-bg"] = "#e3ddd3",
      ["shell-edge"] = "#b8afa2",
      bg = "#f2ede5",
      surface = "#f9f6f0",
      selected = "#fffdf9",
      ["tile-selected"] = "#f2ede5",
      border = "#d5cdc0",
      mark = "#ad4920",
      amber = "#945200",
      fg = "#24201c",
      sub = "#615a50",
      green = "#2b7a3d",
      red = "#b82d20",
      ["red-bg"] = "#f0dbd4",
      purple = "#7d38a0",
      ["purple-bg"] = "#e8dce9",
      teal = "#176b6d",
      ["teal-bg"] = "#d8e5e1",
      ["amber-bg"] = "#efe0c8",
      ["tag-bg"] = "#e3ddd3",
    },
  },
}

-- The theme a surface takes over an app (bundle ID -> theme); neutral over any
-- other.
local APP_THEMES = {
  [ghostty.BUNDLE_ID] = "gruvbox",
}

-- Off, every surface is neutral, whatever app it is over.
local PER_APP_THEMES = false

function M.themeFor(bundleId)
  return PER_APP_THEMES and APP_THEMES[bundleId] or "neutral"
end

function M.appearance()
  -- "Dark" in dark mode, nil in light mode
  return hs.host.interfaceStyle() == "Dark" and "dark" or "light"
end

function M.palette(themeName, appearance)
  local theme = PALETTES[themeName] or error("ui_theme: unknown theme: " .. tostring(themeName))
  return theme[appearance] or error("ui_theme: unknown appearance: " .. tostring(appearance))
end

return M
