-- Ghostty location tags and window-row formatting (ghostty.lua and
-- hud_rows.lua, wired into hud.lua): leading "(<machine>) " stripped into a
-- tag, green for this machine and a deterministic remote tone for any other.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, uiTheme, loadMod, test = h.eq, h.uiTheme, h.loadMod, h.test
local GHOSTTY_APP = d.GHOSTTY_APP

local REMOTE_SET = { blue = true, teal = true }
local BELL = "\240\159\148\148"

test("ghostty.parseWindowTitle strips valid leading (<machine>) and leaves others alone", function()
  local ghostty = require("ghostty")

  local title, machine = ghostty.parseWindowTitle("(mbp) [eye-breaks]")
  eq(title, "[eye-breaks]", "tmux session body")
  eq(machine, "mbp", "tmux session machine")

  title, machine = ghostty.parseWindowTitle("(vm-8cpu) fish: ~/work")
  eq(title, "fish: ~/work", "fish idle body")
  eq(machine, "vm-8cpu", "hyphenated machine")

  title, machine = ghostty.parseWindowTitle("(box_1.dev) * agy: Review PR")
  eq(title, "* agy: Review PR", "agy body with status marker")
  eq(machine, "box_1.dev", "underscore and dot in machine")

  title, machine = ghostty.parseWindowTitle(BELL .. " (vm-8cpu) [bench]")
  eq(title, BELL .. " [bench]", "bell prefix preserved on stripped title")
  eq(machine, "vm-8cpu", "machine parsed after bell prefix")

  for _, raw in ipairs({
    "[vm/api]",
    "~/.dotfiles",
    "(mbp)",
    "(mbp)   ",
    "() [main]",
    "(two words) [main]",
    BELL .. " ~/.dotfiles",
    BELL .. " (mbp)",
    "",
  }) do
    local t, m = ghostty.parseWindowTitle(raw)
    eq(t, raw, "unchanged title for " .. string.format("%q", raw))
    eq(m, nil, "no machine for " .. string.format("%q", raw))
  end
end)

test("machineTone gives local green and remotes deterministic non-green tones", function()
  loadMod()
  local hudRows = require("hud_rows")

  eq(hudRows.machineTone("mbp", "mbp"), "green", "local machine is green")
  local seen = {}
  for _, host in ipairs({ "vm-1", "vm-2", "vm-3", "vm-4", "gpu-box", "build-01", "dev-node", "worker-a" }) do
    local tone = hudRows.machineTone(host, "mbp")
    assert(REMOTE_SET[tone], "remote tone in REMOTE_SET for " .. host .. ": " .. tostring(tone))
    seen[tone] = true
  end
  for tone in pairs(REMOTE_SET) do
    assert(seen[tone], "remote tone reachable: " .. tone)
  end
end)

test("Ghostty windows strip machine prefix and carry location tags in App and All panes", function()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    windows = {
      {
        id = 101,
        title = "(mbp) [eye-breaks]",
        appBundleId = "com.mitchellh.ghostty",
        appName = "Ghostty",
        lastFocusOrder = 0,
      },
      {
        id = 102,
        title = BELL .. " (vm-8cpu) [backend]",
        appBundleId = "com.mitchellh.ghostty",
        appName = "Ghostty",
        lastFocusOrder = 1,
      },
      {
        id = 103,
        title = "~/.dotfiles",
        appBundleId = "com.mitchellh.ghostty",
        appName = "Ghostty",
        lastFocusOrder = 2,
      },
    },
  })
  local hudRows = require("hud_rows")
  local expectedRemoteTone = hudRows.machineTone("vm-8cpu", "mbp")

  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  for _, paneName in ipairs({ "app_windows", "all_windows" }) do
    local rows = d.world.lastPayload.panes[paneName].rows
    eq(rows[1].title, "[eye-breaks]", paneName .. " strips local machine prefix")
    eq(rows[1].tag.text, "mbp", paneName .. " local machine tag text")
    eq(rows[1].tag.tone, "green", paneName .. " local machine tag is green")
    eq(rows[1].app, "Ghostty", paneName .. " carries appName for Search")

    eq(rows[2].title, BELL .. " [backend]", paneName .. " strips remote machine prefix and keeps bell")
    eq(rows[2].tag.text, "vm-8cpu", paneName .. " remote machine tag text")
    eq(rows[2].tag.tone, expectedRemoteTone, paneName .. " remote machine tag tone")

    eq(rows[3].title, "~/.dotfiles", paneName .. " leaves plain Ghostty title alone")
    eq(rows[3].tag, nil, paneName .. " plain Ghostty window has no tag")
  end
end)

test("every variable hud.css reads is a size or a colour of every palette", function()
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  local names = {}
  for name in css:gmatch("var%(%-%-([%w-]+)%)") do
    names[name] = true
  end
  assert(names["blue-bg"], "the scan finds the variables")
  for name in pairs(names) do
    if uiTheme.hud.sizes[name] == nil then
      for _, theme in ipairs({ "gruvbox", "neutral" }) do
        for _, appearance in ipairs({ "dark", "light" }) do
          assert(uiTheme.palette(theme, appearance)[name], theme .. "/" .. appearance .. " lacks --" .. name)
        end
      end
    end
  end
end)

test("every tone a tag carries has a .row-tag rule in hud.css", function()
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  local tones = { "green", "amber", "purple" }
  for tone in pairs(REMOTE_SET) do
    table.insert(tones, tone)
  end
  for _, tone in ipairs(tones) do
    assert(css:find(".row-tag." .. tone .. " {", 1, true), "hud.css lacks .row-tag." .. tone)
  end
end)

test("failing machine_name.sh alerts and raises on HUD load", function()
  local ok, err = pcall(loadMod, { machineNameFail = true })
  eq(ok, false, "load raises when machine_name.sh fails")
  assert(tostring(err):find("reading machine name failed", 1, true), "error explains failure: " .. tostring(err))
  assert(#d.world.alerts >= 1, "failure alerted")
end)

h.finish()
