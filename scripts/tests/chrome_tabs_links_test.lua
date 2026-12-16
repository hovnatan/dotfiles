-- chrome_tabs.lua's links, which windowd window is which reported one: learned
-- from titles, and used where a title does not say (Chrome gives a window none
-- at times, and windowd then lists it as "Google Chrome").
-- Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, test = h.eq, h.test
local doubles = require("chrome_tabs_doubles")
local loadFresh, makeWindowdChrome = doubles.loadFresh, doubles.makeWindowdChrome
local makeWindow, makeSnapshot = d.snapshotWindow, d.snapshot

local WORK, HOME = "Alice (alice@work.example)", "Alice (alice@home.example)"

local function titled(id, tab, profile)
  return makeWindowdChrome({ id = id, title = tab .. " - Google Chrome - " .. profile })
end
local function untitled(id)
  return makeWindowdChrome({ id = id, title = "Google Chrome" })
end

local STANDUP = makeWindow({ id = 1, activeTabTitle = "Standup", groups = { "gsuite" } })
local DOCS = makeWindow({ id = 2, activeTabTitle = "Docs", groups = { "ops" } })
local MAIL = makeWindow({ id = 3, activeTabTitle = "Mail", groups = { "inbox" } })
local HOME_WINDOW = titled(103, "Mail", HOME)

local function report(mod, profileKey, windows, sentAt)
  assert(mod.updateSnapshot(makeSnapshot(profileKey, windows, sentAt)))
end

-- chrome_tabs.lua after an opening at which every window had its title: 101 is
-- Standup and 102 Docs, of the work profile, and 103 Mail, of the home one.
local function allKnown()
  local mod, world = loadFresh()
  report(mod, "prof-work", { STANDUP, DOCS })
  report(mod, "prof-home", { MAIL })
  mod.describe({ titled(101, "Standup", WORK), titled(102, "Docs", WORK), HOME_WINDOW })
  return mod, world
end

test("windows with no title keep their groups, tab titles and profiles, several at once", function()
  local mod = allKnown()
  report(mod, "prof-work", {
    makeWindow({ id = 1, activeTabTitle = "Retro", activeTabAudible = true, groups = { "gsuite" } }),
    DOCS,
  })
  local info = mod.describe({ untitled(101), makeWindowdChrome({ id = 102, title = "" }), HOME_WINDOW })
  eq(info[101].group, "gsuite", "its group")
  eq(info[101].title, "Retro", "its tab's title, as last reported")
  eq(info[101].profile, WORK, "its profile")
  eq(info[101].media, "audio", "and its sound")
  eq(info[102].group, "ops", "the other's group")
  eq(info[102].profile, WORK, "and profile")
  eq(info[103].group, "inbox", "the titled one keeps its own")
end)

test("a window never seen with a title is left as windowd lists it, and logged once", function()
  local mod, world = allKnown()
  for _ = 1, 2 do
    local info = mod.describe({ untitled(109), titled(101, "Standup", WORK), HOME_WINDOW })
    eq(info[109].group, nil, "no group guessed")
    eq(info[109].title, "Google Chrome", "as windowd lists it")
    eq(info[109].profile, nil, "no profile guessed")
  end
  local _, count = table.concat(world.logs, "\n"):gsub("no title for window 109", "")
  eq(count, 1, "logged once")
end)

test("a tab switched since the snapshot leaves the window its group, under its new title", function()
  local mod = allKnown()
  local info = mod.describe({ titled(101, "Calendar", WORK), titled(102, "Docs", WORK), HOME_WINDOW })
  eq(info[101].group, "gsuite", "the group")
  eq(info[101].title, "Calendar", "the title windowd has")
end)

test("windows come to share a title: each keeps its group, and one not known gets what is left", function()
  local mod = allKnown()
  report(mod, "prof-work", {
    makeWindow({ id = 1, activeTabTitle = "New Tab", groups = { "gsuite" } }),
    makeWindow({ id = 2, activeTabTitle = "New Tab", groups = { "ops" } }),
    makeWindow({ id = 4, activeTabTitle = "New Tab", groups = { "dev" } }),
  })
  local info = mod.describe({
    titled(104, "New Tab", WORK),
    titled(102, "New Tab", WORK),
    titled(101, "New Tab", WORK),
    HOME_WINDOW,
  })
  eq(info[101].group, "gsuite", "the first")
  eq(info[102].group, "ops", "the second")
  eq(info[104].group, "dev", "the new one")
end)

test("a pairing that a tie or a likeness decided is not remembered", function()
  local mod = loadFresh()
  report(mod, "prof-work", {
    makeWindow({ id = 1, activeTabTitle = "New Tab", fullscreen = true, groups = { "gsuite" } }),
    makeWindow({ id = 2, activeTabTitle = "New Tab", groups = { "ops" } }),
  })
  local full = makeWindowdChrome({ id = 101, title = "New Tab - Google Chrome - " .. WORK, isFullscreen = true })
  local info = mod.describe({ full, titled(102, "New Tab", WORK) })
  eq(info[101].group, "gsuite", "told apart by full screen")
  eq(info[102].group, "ops", "the other")
  info = mod.describe({ untitled(101), untitled(102) })
  eq(info[101].group, nil, "but not sure enough to keep")
  eq(info[102].group, nil, "nor the other")
end)

test("a title that names another window corrects what was remembered", function()
  local mod = allKnown()
  report(mod, "prof-work", {
    makeWindow({ id = 1, activeTabTitle = "Docs", groups = { "gsuite" } }),
    makeWindow({ id = 2, activeTabTitle = "Standup", groups = { "ops" } }),
  })
  mod.describe({ titled(101, "Standup", WORK), HOME_WINDOW, untitled(102) })
  local info = mod.describe({ untitled(101), untitled(102), HOME_WINDOW })
  eq(info[101].group, "ops", "101 is the window its title named")
  eq(info[102].group, nil, "which 102 no longer is")
end)

test("a closed window is forgotten, though not while windowd is still finding windows", function()
  local mod = allKnown()
  local finding = { HOME_WINDOW, searching = true }
  mod.describe(finding)
  eq(mod.describe({ untitled(101), HOME_WINDOW })[101].group, "gsuite", "kept while windowd searches")
  mod.describe({ HOME_WINDOW })
  eq(mod.describe({ untitled(101), HOME_WINDOW })[101].group, nil, "forgotten once its list lacks it")
end)

test("an extension loaded anew takes the place of its old key, links and all", function()
  local mod, world = allKnown()
  report(mod, "prof-work-anew", {
    makeWindow({ id = 1, activeTabTitle = "Standup", groups = { "renamed" } }),
    DOCS,
  }, 1700000000500)
  eq(mod.status().profiles, 2, "the old snapshot is dropped")
  eq(mod.status().bindings["prof-work"], nil, "with its binding")
  eq(mod.status().bindings["prof-work-anew"], WORK, "which is the new key's")
  assert(table.concat(world.logs, "\n"):find("profile prof-wor sends as prof-wor", 1, true), "logged")
  local info = mod.describe({ titled(101, "Standup", WORK), untitled(102), HOME_WINDOW })
  eq(info[101].group, "renamed", "a titled window goes by the new report")
  eq(info[102].group, "ops", "one with no title is known still")
end)

test("a bare title binds no profile, even with a tab of that very name", function()
  local mod = loadFresh()
  report(mod, "prof-new", { makeWindow({ id = 1, activeTabTitle = "Google Chrome", groups = { "dev" } }) })
  mod.describe({ untitled(101) })
  eq(next(mod.status().bindings), nil, "nothing bound")
end)

test("links outlive a reload, and a state saved before there were any is taken", function()
  local mod, world = allKnown()
  eq(world.settings["chrome_tabs.state"].links["101"].window, 1, "saved when learned, by window id")
  local writes = world.settingsWrites
  mod.describe({ titled(101, "Standup", WORK), titled(102, "Docs", WORK), HOME_WINDOW })
  eq(world.settingsWrites, writes, "not written again with nothing new")

  local saved = world.settings
  mod = loadFresh({ settings = saved })
  mod.start()
  eq(mod.describe({ untitled(101), HOME_WINDOW })[101].group, "gsuite", "known after a reload")

  saved["chrome_tabs.state"].links = nil
  mod = loadFresh({ settings = saved })
  mod.start()
  eq(mod.describe({ untitled(101), HOME_WINDOW })[101].group, nil, "none saved, none known")

  saved["chrome_tabs.state"].links = { ["101"] = { window = "1" } }
  mod, world = loadFresh({ settings = saved })
  eq(pcall(mod.start), false, "a malformed one fails")
  assert(world.alerts[1]:find("link 101 is invalid", 1, true), "naming it: " .. tostring(world.alerts[1]))
end)

h.finish()
