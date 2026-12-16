-- chrome_tabs.lua and chrome_tabs_match.lua on a window Chrome gives no title
-- for at the time, which windowd lists as "Google Chrome": found by elimination
-- among the windows the extensions reported, or left alone.
-- Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, test = h.eq, h.test
local doubles = require("chrome_tabs_doubles")
local loadFresh, makeWindowdChrome = doubles.loadFresh, doubles.makeWindowdChrome
local makeWindow, makeSnapshot = d.snapshotWindow, d.snapshot

local WORK, HOME = "Alice (alice@work.example)", "Alice (alice@home.example)"

local HOME_WINDOW = makeWindowdChrome({ id = 102, title = "Mail - Google Chrome - " .. HOME })

-- chrome_tabs.lua with the work profile ("Standup", in gsuite) and the home one
-- ("Mail", in inbox) reported, and both bound by an opening while they had titles.
local function bothBound()
  local mod, world = loadFresh()
  assert(mod.updateSnapshot(makeSnapshot("prof-work", {
    makeWindow({ id = 1, activeTabTitle = "Standup", groups = { "gsuite" } }),
  })))
  assert(mod.updateSnapshot(makeSnapshot("prof-home", {
    makeWindow({ id = 2, activeTabTitle = "Mail", groups = { "inbox" } }),
  })))
  mod.describe({
    makeWindowdChrome({ id = 101, title = "Standup - Google Chrome - " .. WORK }),
    HOME_WINDOW,
  })
  eq(mod.status().bindings["prof-work"], WORK, "work bound")
  eq(mod.status().bindings["prof-home"], HOME, "home bound")
  return mod, world
end

test("the one window without a title is the one reported window left over", function()
  for _, bare in ipairs({ "Google Chrome", "" }) do
    local mod = bothBound()
    local info = mod.describe({ makeWindowdChrome({ id = 101, title = bare }), HOME_WINDOW })
    eq(info[101].group, "gsuite", "its group")
    eq(info[101].title, "Standup", "its tab's title")
    eq(info[101].profile, WORK, "the profile its extension is bound to")
    eq(info[102].group, "inbox", "the titled window keeps its own")
    eq(mod.status().bindings["prof-work"], WORK, "the binding stands")
  end
end)

test("a pop-out window that is not full screen is told from it", function()
  local mod = bothBound()
  assert(mod.updateSnapshot(makeSnapshot("prof-work", {
    makeWindow({ id = 1, activeTabTitle = "Standup", fullscreen = true, groups = { "gsuite" } }),
    makeWindow({ id = 3, activeTabTitle = "Standup" }),
  })))
  local info =
    mod.describe({ makeWindowdChrome({ id = 101, title = "Google Chrome", isFullscreen = true }), HOME_WINDOW })
  eq(info[101].group, "gsuite", "the full-screen one's group")
end)

test("two reported windows it could be: left alone, and logged once", function()
  local mod, world = bothBound()
  assert(mod.updateSnapshot(makeSnapshot("prof-work", {
    makeWindow({ id = 1, activeTabTitle = "Standup", groups = { "gsuite" } }),
    makeWindow({ id = 3, activeTabTitle = "Docs", groups = { "ops" } }),
  })))
  for _ = 1, 2 do
    local info = mod.describe({ makeWindowdChrome({ id = 101, title = "Google Chrome" }), HOME_WINDOW })
    eq(info[101].group, nil, "no group guessed")
    eq(info[101].title, "Google Chrome", "as windowd lists it")
    eq(info[101].profile, nil, "no profile guessed")
  end
  local _, count = table.concat(world.logs, "\n"):gsub("no title for window 101", "")
  eq(count, 1, "logged once")
end)

test("two windows without a title and one reported: both left alone", function()
  local mod = bothBound()
  local info = mod.describe({
    makeWindowdChrome({ id = 101, title = "Google Chrome" }),
    makeWindowdChrome({ id = 103, title = "Google Chrome" }),
    HOME_WINDOW,
  })
  eq(info[101].group, nil, "the first")
  eq(info[103].group, nil, "the second")
end)

test("a reported window that may be a titled one of its profile is not given away", function()
  -- The tab in front was changed since the snapshot, so nothing matches it.
  local mod = bothBound()
  local info = mod.describe({
    makeWindowdChrome({ id = 101, title = "Calendar - Google Chrome - " .. WORK }),
    makeWindowdChrome({ id = 103, title = "Google Chrome" }),
    HOME_WINDOW,
  })
  eq(info[103].group, nil, "left alone")
  eq(info[103].profile, nil, "with no profile guessed")
end)

test("a bare title binds no profile, even with a tab of that very name", function()
  local mod = loadFresh()
  assert(mod.updateSnapshot(makeSnapshot("prof-new", {
    makeWindow({ id = 1, activeTabTitle = "Google Chrome", groups = { "dev" } }),
  })))
  local info = mod.describe({ makeWindowdChrome({ id = 101, title = "Google Chrome" }) })
  eq(next(mod.status().bindings), nil, "nothing bound")
  eq(info[101].group, "dev", "its group is known all the same")
  eq(info[101].profile, nil, "its profile is not")
end)

test("a key an extension had before it was loaded anew does not count against it", function()
  local mod = bothBound()
  assert(mod.updateSnapshot(makeSnapshot("prof-work-anew", {
    makeWindow({ id = 1, activeTabTitle = "Retro", groups = { "gsuite" } }),
  }, 1700000000500)))
  mod.describe({ makeWindowdChrome({ id = 101, title = "Retro - Google Chrome - " .. WORK }), HOME_WINDOW })
  eq(mod.status().bindings["prof-work-anew"], WORK, "the new key is bound too")
  local info = mod.describe({ makeWindowdChrome({ id = 101, title = "Google Chrome" }), HOME_WINDOW })
  eq(info[101].title, "Retro", "the newer snapshot's window")
end)

h.finish()
