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

test("every variable hud.css and picker.html read is a size, a colour of every palette, or their own", function()
  local pages = {
    { file = "/home/.hammerspoon/hud.css", sizes = uiTheme.hud.sizes, sentinel = "red-bg" },
    { file = "/home/.hammerspoon/picker.html", sizes = uiTheme.picker.sizes, sentinel = "selected-fg" },
  }
  for _, page in ipairs(pages) do
    local src = assert(io.open(arg[1] .. page.file)):read("a")
    local names = {}
    for name in src:gmatch("var%(%-%-([%w-]+)%)") do
      names[name] = true
    end
    assert(names[page.sentinel], page.file .. ": the scan finds the variables")
    local declared = {}
    for name in src:gmatch("%-%-([%w-]+):") do
      declared[name] = true
    end
    for name in pairs(names) do
      if page.sizes[name] == nil and not declared[name] then
        eachPalette(function(p, which)
          assert(p[name], which .. " lacks --" .. name .. " (read by " .. page.file .. ")")
        end)
      end
    end
  end
  assert(not pcall(uiTheme.palette, "bogus"), "unknown appearance raises loudly")
end)

test("the break screen's text reads on its dark cover: 4.5:1, its receding hint 3.0:1", function()
  local p = uiTheme.palette("dark")
  for _, pair in ipairs({
    { "sub", "shell-bg", 4.5 },
    { "meta", "shell-bg", 3.0 },
    { "fg", "surface", 4.5 },
  }) do
    local ratio = contrast(p[pair[1]], p[pair[2]])
    assert(ratio >= pair[3], ("%s on %s is %.2f:1"):format(pair[1], pair[2], ratio))
  end
end)

test("the focus accent, coloured Badges and toast fills clear 4.5:1 in every palette", function()
  local pairs = {
    { "mark", "shell-bg" },
    { "mark", "mark-bg" },
    { "amber", "shell-bg" },
    { "amber", "amber-bg" },
    { "red", "shell-bg" },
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
    -- Selected rows use CSS AccentColor (macOS System Settings accent, blue #007aff by default).
    local accentRatio = contrast(p["selected-fg"], "#007aff")
    assert(accentRatio >= 4.0, ("%s: selected-fg on macOS blue AccentColor is %.2f:1"):format(which, accentRatio))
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

test("HUD uses Spotlight 17 pt results sizing, independent of Picker/Toast/Edge tab", function()
  local sizes = uiTheme.hud.sizes
  h.eq(sizes["font-title"], 17, "HUD row title matches Spotlight 17 pt")
  h.eq(sizes["font-heading"], 17, "HUD header/search matches Spotlight 17 pt")
  h.eq(sizes["font-detail"], 15, "HUD row second line matches Spotlight 15 pt")
  h.eq(sizes.icon, 44, "HUD icon canvas yields Spotlight's ~35 pt visible shape")
  h.eq(uiTheme.picker.sizes.title, 15.5, "Picker title keeps its own 15.5 pt")
  h.eq(uiTheme.picker.sizes.row, 56, "Picker row height stays decoupled from HUD rows")
  h.eq(uiTheme.toast.textSize, 16, "Toast keeps its own 16 pt")
  h.eq(uiTheme.edgeTab.text, 14.5, "Edge tab keeps its own 14.5 pt")
end)

h.finish()
