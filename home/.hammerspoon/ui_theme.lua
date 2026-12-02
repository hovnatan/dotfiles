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

-- Opaque HUD palettes. Keys match the CSS custom properties in hud.html and
-- picker.html.
local PALETTES = {
  gruvbox = {
    dark = {
      ["shell-bg"] = "#1d2021",
      ["shell-edge"] = "#665c54",
      bg = "#282828",
      surface = "#3c3836",
      selected = "#504945",
      border = "#504945",
      mark = "#d79921",
      amber = "#d79921",
      fg = "#ebdbb2",
      sub = "#a89984",
      green = "#98971a",
      ["green-bg"] = "rgba(152, 151, 26, 0.22)",
      red = "#cc241d",
      ["red-bg"] = "rgba(204, 36, 29, 0.26)",
      purple = "#b16286",
      ["purple-bg"] = "rgba(177, 98, 134, 0.26)",
      blue = "#83a598",
      ["blue-bg"] = "rgba(69, 133, 136, 0.26)",
      teal = "#8ec07c",
      ["teal-bg"] = "rgba(104, 157, 106, 0.24)",
      ["amber-bg"] = "rgba(215, 153, 33, 0.22)",
    },
    light = {
      ["shell-bg"] = "#ebdbb2",
      ["shell-edge"] = "#bdae93",
      bg = "#fbf1c7",
      surface = "#ebdbb2",
      selected = "#d5c4a1",
      border = "#d5c4a1",
      mark = "#b57614",
      amber = "#b57614",
      fg = "#3c3836",
      sub = "#7c6f64",
      green = "#79740e",
      ["green-bg"] = "rgba(121, 116, 14, 0.16)",
      red = "#9d0006",
      ["red-bg"] = "rgba(157, 0, 6, 0.16)",
      purple = "#8f3f71",
      ["purple-bg"] = "rgba(143, 63, 113, 0.16)",
      blue = "#076678",
      ["blue-bg"] = "rgba(7, 102, 120, 0.16)",
      teal = "#427b58",
      ["teal-bg"] = "rgba(66, 123, 88, 0.16)",
      ["amber-bg"] = "rgba(181, 118, 20, 0.16)",
    },
  },
  neutral = {
    dark = {
      ["shell-bg"] = "#141416",
      ["shell-edge"] = "#525257",
      bg = "#1e1e1f",
      surface = "#2c2c2e",
      selected = "#3a3a3c",
      border = "#3d3d40",
      mark = "#0a84ff",
      amber = "#ff9f0a",
      fg = "#f5f5f7",
      sub = "#98989d",
      green = "#30d158",
      ["green-bg"] = "rgba(48, 209, 88, 0.18)",
      red = "#ff453a",
      ["red-bg"] = "rgba(255, 69, 58, 0.2)",
      purple = "#bf5af2",
      ["purple-bg"] = "rgba(191, 90, 242, 0.2)",
      blue = "#0a84ff",
      ["blue-bg"] = "rgba(10, 132, 255, 0.2)",
      teal = "#40c8e0",
      ["teal-bg"] = "rgba(64, 200, 224, 0.2)",
      ["amber-bg"] = "rgba(255, 159, 10, 0.2)",
    },
    light = {
      ["shell-bg"] = "#e8e8ed",
      ["shell-edge"] = "#b8b8c2",
      bg = "#f7f7f8",
      surface = "#ececef",
      selected = "#e1e1e6",
      border = "#d6d6dc",
      mark = "#0066cc",
      amber = "#b06000",
      fg = "#1d1d1f",
      sub = "#6e6e73",
      green = "#1e8e3e",
      ["green-bg"] = "rgba(30, 142, 62, 0.14)",
      red = "#d93025",
      ["red-bg"] = "rgba(217, 48, 37, 0.14)",
      purple = "#8430ce",
      ["purple-bg"] = "rgba(132, 48, 206, 0.14)",
      blue = "#0066cc",
      ["blue-bg"] = "rgba(0, 102, 204, 0.14)",
      teal = "#00838f",
      ["teal-bg"] = "rgba(0, 131, 143, 0.14)",
      ["amber-bg"] = "rgba(176, 96, 0, 0.14)",
    },
  },
}

-- The theme a surface takes over an app (bundle ID -> theme); neutral over any
-- other.
local APP_THEMES = {
  [ghostty.BUNDLE_ID] = "gruvbox",
}

function M.themeFor(bundleId)
  return APP_THEMES[bundleId] or "neutral"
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
