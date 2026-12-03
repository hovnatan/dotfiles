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
  paneW = px(460),
  sizes = {
    ["shell-border"] = 2,
    ["shell-pad"] = 10,
    ["rail-w"] = px(236),
    gap = 10,
    ["pane-border"] = 1,
    header = px(40),
    ["body-pad"] = 6,
    row = px(48),
    ["pane-h"] = px(432),
    icon = px(26),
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
      ["green-bg"] = "#414025",
      red = "#cc241d",
      ["red-bg"] = "#532725",
      purple = "#b16286",
      ["purple-bg"] = "#4c3740",
      blue = "#83a598",
      ["blue-bg"] = "#304041",
      teal = "#8ec07c",
      ["teal-bg"] = "#374438",
      ["amber-bg"] = "#4f4126",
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
      ["green-bg"] = "#d9cb98",
      red = "#9d0006",
      ["red-bg"] = "#dfb896",
      purple = "#8f3f71",
      ["purple-bg"] = "#dcc2a8",
      blue = "#076678",
      ["blue-bg"] = "#c7c8a9",
      teal = "#427b58",
      ["teal-bg"] = "#d0cca4",
      ["amber-bg"] = "#e2cb99",
    },
  },
  neutral = {
    dark = {
      ["shell-bg"] = "#141416",
      ["shell-edge"] = "#525257",
      bg = "#1e1e1f",
      surface = "#2c2c2e",
      selected = "#3a3a3c",
      ["tile-selected"] = "#2c2c2e",
      border = "#3d3d40",
      mark = "#0a84ff",
      amber = "#ff9f0a",
      fg = "#f5f5f7",
      sub = "#98989d",
      green = "#30d158",
      ["green-bg"] = "#213e29",
      red = "#ff453a",
      ["red-bg"] = "#4b2624",
      purple = "#bf5af2",
      ["purple-bg"] = "#3e2a49",
      blue = "#0a84ff",
      ["blue-bg"] = "#1a324c",
      teal = "#40c8e0",
      ["teal-bg"] = "#254046",
      ["amber-bg"] = "#4b381b",
    },
    light = {
      ["shell-bg"] = "#dcdce1",
      ["shell-edge"] = "#b0b0ba",
      bg = "#ececef",
      surface = "#f5f5f7",
      selected = "#ffffff",
      ["tile-selected"] = "#ececef",
      border = "#cbcbd2",
      mark = "#0066cc",
      amber = "#b06000",
      fg = "#1d1d1f",
      sub = "#606065",
      green = "#1e8e3e",
      ["green-bg"] = "#cfdfd6",
      red = "#d93025",
      ["red-bg"] = "#e9d2d3",
      purple = "#8430ce",
      ["purple-bg"] = "#ddd2ea",
      blue = "#0066cc",
      ["blue-bg"] = "#cbd9ea",
      teal = "#00838f",
      ["teal-bg"] = "#cbdde2",
      ["amber-bg"] = "#e4d8ce",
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
