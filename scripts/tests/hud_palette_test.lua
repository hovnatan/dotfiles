-- ui_theme.lua's palettes against what hud.css asks of them: every colour it
-- reads is there, and what has to stand out does.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local uiTheme, test = h.uiTheme, h.test

local function eachPalette(fn)
  for _, theme in ipairs({ "gruvbox", "neutral" }) do
    for _, appearance in ipairs({ "dark", "light" }) do
      fn(uiTheme.palette(theme, appearance), theme .. "/" .. appearance)
    end
  end
end

-- WCAG 2 relative luminance of "#rrggbb", and the contrast ratio of two.
local function luminance(hex)
  local sum = 0
  for i, weight in ipairs({ 0.2126, 0.7152, 0.0722 }) do
    local c = tonumber(hex:sub(2 * i, 2 * i + 1), 16) / 255
    sum = sum + weight * (c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4)
  end
  return sum
end

local function contrast(a, b)
  local la, lb = luminance(a), luminance(b)
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05)
end

test("every variable hud.css reads is a size or a colour of every palette", function()
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  local names = {}
  for name in css:gmatch("var%(%-%-([%w-]+)%)") do
    names[name] = true
  end
  assert(names["amber-bg"], "the scan finds the variables")
  for name in pairs(names) do
    if uiTheme.hud.sizes[name] == nil then
      eachPalette(function(p, which)
        assert(p[name], which .. " lacks --" .. name)
      end)
    end
  end
end)

test("what is selected is brighter than the Pane it lies on, in every palette", function()
  eachPalette(function(p, which)
    assert(luminance(p.selected) > luminance(p.bg), which .. ": selected is no brighter than bg")
  end)
end)

test("a Tile's second line and count read at 4.5:1 or better, selected or not, in every palette", function()
  eachPalette(function(p, which)
    for _, under in ipairs({ "shell-bg", "tile-selected" }) do
      local ratio = contrast(p.sub, p[under])
      assert(ratio >= 4.5, ("%s: sub on %s is %.2f:1"):format(which, under, ratio))
    end
  end)
end)

test("a neutral Tag's fill stands out from both unselected and selected Rows, in every palette", function()
  eachPalette(function(p, which)
    for _, under in ipairs({ "bg", "selected" }) do
      local ratio = contrast(p["tag-bg"], p[under])
      assert(ratio >= 1.15, ("%s: tag-bg on %s is %.2f:1"):format(which, under, ratio))
    end
  end)
end)

h.finish()
