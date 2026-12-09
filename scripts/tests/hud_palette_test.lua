-- ui_theme.lua's palettes against what hud.css and picker.html ask of them:
-- every colour they read is there, and what has to stand out does.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local uiTheme, test = h.uiTheme, h.test

local function eachPalette(fn)
  for _, appearance in ipairs({ "dark", "light" }) do
    fn(uiTheme.palette(appearance), appearance)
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

test("every variable hud.css and picker.html read is a size or a colour of every palette", function()
  local pages = {
    { file = "/home/.hammerspoon/hud.css", sizes = uiTheme.hud.sizes, sentinel = "amber-bg" },
    { file = "/home/.hammerspoon/picker.html", sizes = uiTheme.picker.sizes, sentinel = "selected-sub" },
  }
  for _, page in ipairs(pages) do
    local src = assert(io.open(arg[1] .. page.file)):read("a")
    local names = {}
    for name in src:gmatch("var%(%-%-([%w-]+)%)") do
      names[name] = true
    end
    assert(names[page.sentinel], page.file .. ": the scan finds the variables")
    for name in pairs(names) do
      if page.sizes[name] == nil then
        eachPalette(function(p, which)
          assert(p[name], which .. " lacks --" .. name .. " (read by " .. page.file .. ")")
        end)
      end
    end
  end
  assert(not pcall(uiTheme.palette, "bogus"), "unknown appearance raises loudly")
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

test("neutral Tags and keycaps stand out on unselected and selected Rows without inverting elevation", function()
  eachPalette(function(p, which)
    local tagRatio = contrast(p["tag-bg"], p.bg)
    assert(tagRatio >= 1.15, ("%s: tag-bg on bg is %.2f:1"):format(which, tagRatio))
    local selRatio = contrast(p["selected-surface"], p.selected)
    assert(selRatio >= 1.15, ("%s: selected-surface on selected is %.2f:1"):format(which, selRatio))
    local borderRatio = contrast(p["selected-border"], p.selected)
    assert(borderRatio >= 1.4, ("%s: selected-border on selected is %.2f:1"):format(which, borderRatio))
    if luminance(p["tag-bg"]) > luminance(p.bg) then
      assert(
        luminance(p["selected-surface"]) > luminance(p.selected),
        which .. ": selected-surface must stay lifted above selected when tag-bg lifts above bg"
      )
    end
  end)
end)

test("secondary text, focus accent, coloured pills, and toast fills clear 4.5:1 in every palette", function()
  local pairs = {
    { "sub", "bg" },
    { "sub", "tag-bg" },
    { "sub", "selected" },
    { "selected-sub", "selected" },
    { "selected-sub", "selected-surface" },
    { "mark", "bg" },
    { "mark", "selected" },
    { "mark", "mark-bg" },
    { "amber", "amber-bg" },
    { "teal", "teal-bg" },
    { "red", "red-bg" },
    { "purple", "purple-bg" },
    { "green", "green-bg" },
    { "fg", "shell-bg" },
    { "fg", "mark-bg" },
    { "fg", "amber-bg" },
    { "fg", "red-bg" },
    { "fg", "green-bg" },
  }
  eachPalette(function(p, which)
    for _, pair in ipairs(pairs) do
      local ratio = contrast(p[pair[1]], p[pair[2]])
      assert(ratio >= 4.5, ("%s: %s on %s is %.2f:1"):format(which, pair[1], pair[2], ratio))
    end
    local edgeRatio = contrast(p["shell-edge"], p["shell-bg"])
    assert(edgeRatio >= 1.9, ("%s: shell-edge on shell-bg is %.2f:1"):format(which, edgeRatio))
    local activeKeyRatio = contrast(p.selected, p["tile-selected"])
    assert(
      activeKeyRatio >= 1.15,
      ("%s: active tile key-hint fill on tile-selected is %.2f:1"):format(which, activeKeyRatio)
    )
  end)
end)

test("menu-bar and edge-tab pills read at 4.5:1 or better under pill text", function()
  for _, tone in ipairs({ "muted", "red", "purple" }) do
    local fill = uiTheme.pillFill(tone)
    local ratio = contrast(uiTheme.pill.text, fill.hex)
    assert(ratio >= 4.5, ("pill %s under %s is %.2f:1"):format(tone, uiTheme.pill.text, ratio))
    assert(fill.alpha > 0 and fill.alpha <= 1, "pill alpha in (0, 1]")
  end
  assert(not pcall(uiTheme.pillFill, "bogus"), "unknown pill tone raises loudly")
end)

h.finish()
