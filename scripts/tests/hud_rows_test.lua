-- Window-row formatting (ghostty.lua, chrome.lua and hud_rows.lua, wired into
-- hud.lua): a Ghostty title's leading "(<machine>) " stripped into a tag,
-- green for this machine and a deterministic remote tone for any other; a
-- Chrome title's profile suffix and tab group stripped into tags.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, uiTheme, loadMod, test = h.eq, h.uiTheme, h.loadMod, h.test
local GHOSTTY_APP, CHROME_APP = d.GHOSTTY_APP, d.CHROME_APP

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
    eq(rows[1].tags[1].text, "mbp", paneName .. " local machine tag text")
    eq(rows[1].tags[1].tone, "green", paneName .. " local machine tag is green")
    eq(rows[1].app, "Ghostty", paneName .. " carries appName for Search")

    eq(rows[2].title, BELL .. " [backend]", paneName .. " strips remote machine prefix and keeps bell")
    eq(rows[2].tags[1].text, "vm-8cpu", paneName .. " remote machine tag text")
    eq(rows[2].tags[1].tone, expectedRemoteTone, paneName .. " remote machine tag tone")

    eq(rows[3].title, "~/.dotfiles", paneName .. " leaves plain Ghostty title alone")
    eq(#rows[3].tags, 0, paneName .. " plain Ghostty window has no tag")
  end
end)

test("Chrome windows strip suffix and show prominent profile tags", function()
  local mod = loadMod({
    frontApp = CHROME_APP,
    underPid = 20,
    localConfig = { work_chrome_profile = "Profile 1", default_chrome_profile = "Default" },
    chromeLocalState = {
      profile = {
        info_cache = {
          ["Profile 1"] = { name = "alice@work.example" },
          ["Default"] = { name = "alice@personal.example" },
        },
      },
    },
    windows = {
      {
        id = 201,
        title = "Meet - standup - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 0,
      },
      {
        id = 202,
        title = "Inbox - Gmail - Google Chrome - GuestName",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 1,
      },
      {
        id = 203,
        title = "Docs - Google Chrome - Alice (alice@personal.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 2,
      },
      {
        id = 204,
        title = "Meet - OKRs - Part of group gsuite - Camera and microphone recording"
          .. " - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 3,
      },
      {
        id = 205,
        title = "How tabs work - Part of group docs - Chrome Help - Part of group ops - Google Chrome",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 4,
      },
    },
  })
  mod.open({ x = 800, y = 400 }, CHROME_APP)
  eq(d.world.lastPayload.activePane, "app_windows", "multi-window Chrome defaults to app_windows")
  eq(d.world.lastPayload.colors.mark, "#0a84ff", "non-Ghostty uses neutral palette")
  local rows = d.world.lastPayload.panes.app_windows.rows
  eq(rows[1].title, "Meet - standup", "tab title stripped of Chrome/profile suffix")
  eq(rows[1].tags[1].text, "Work", "work profile mapped to Work")
  eq(rows[1].tags[1].tone, "amber", "work profile amber tag")
  eq(rows[2].title, "Inbox - Gmail", "other profile tab title stripped")
  eq(rows[2].tags[1].text, "GuestName", "other profile keeps name")
  eq(rows[2].tags[1].tone, nil, "other profile uses neutral tag")
  eq(rows[3].title, "Docs", "personal tab title stripped")
  eq(rows[3].tags[1].text, "Personal", "default profile mapped to Personal")
  eq(rows[3].tags[1].tone, "purple", "personal profile purple tag")
  eq(#rows[1].tags, 1, "a tab in no group carries the profile tag alone")
  eq(rows[4].title, "Meet - OKRs - Camera and microphone recording", "the tab group is lifted out of the title")
  eq(rows[4].tags[1].text, "Work", "the profile tag comes first")
  eq(rows[4].tags[2].text, "gsuite", "then the tab group of the tab in front")
  eq(rows[4].tags[2].tone, nil, "the tab group tag is neutral")
  eq(rows[5].title, "How tabs work - Part of group docs - Chrome Help", "a page title naming a group keeps it")
  eq(#rows[5].tags, 1, "one profile, no profile tag")
  eq(rows[5].tags[1].text, "ops", "Chrome's own marker is the last one")

  local allRows = d.world.lastPayload.panes.all_windows.rows
  eq(allRows[1].detail, "current", "All windows drops app name, marks current row")
  eq(allRows[1].tags[1].text, "Work", "All windows carries work profile tag")
  eq(allRows[1].tags[1].tone, "amber", "All windows work tag is amber")
  eq(allRows[2].detail, "", "All windows has no app-name footer on other rows")
  eq(allRows[2].tags[1].text, "GuestName", "All windows carries other profile tag")
  eq(allRows[2].tags[1].tone, nil, "All windows other profile tag is neutral")
  eq(allRows[3].detail, "", "All windows has no app-name footer on personal row")
  eq(allRows[3].tags[1].text, "Personal", "All windows carries personal profile tag")
  eq(allRows[3].tags[1].tone, "purple", "All windows personal tag is purple")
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
