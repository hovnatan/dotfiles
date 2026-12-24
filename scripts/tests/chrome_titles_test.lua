-- chrome_titles.lua: a Chrome window's title and profile, kept through the times
-- Chrome gives it none. Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local eq, test = h.eq, h.test

local function window(id, title)
  return { id = id, title = title, appBundleId = "com.google.Chrome", appName = "Google Chrome" }
end
local NAMED = window(101, "gsuite - Audio playing - Google Chrome - Alice")
local OTHER = window(102, "Docs - Google Chrome - Bob")

local function loadFresh()
  package.loaded.chrome_titles = nil
  return require("chrome_titles").describe
end

test("a window goes by its name and profile, and keeps them while it has no title", function()
  local describe = loadFresh()
  for _, title in ipairs({ NAMED.title, "", "Google Chrome" }) do
    local info = describe({ window(101, title), OTHER })
    eq(info[101].title, "gsuite", string.format("titled %q: the name", title))
    eq(info[101].profile, "Alice", string.format("titled %q: the profile", title))
    eq(info[102].title, "Docs", "the other its own")
  end
  eq(describe({ window(101, "news - Google Chrome - Alice") })[101].title, "news", "a new name takes its place")
end)

test("a window never seen with a title is left as windowd lists it", function()
  local info = loadFresh()({ window(109, "Google Chrome") })
  eq(info[109].title, "Google Chrome", "as listed")
  eq(info[109].profile, nil, "no profile guessed")
end)

test("a closed window is forgotten, though not while windowd is still finding windows", function()
  local describe = loadFresh()
  describe({ NAMED })
  describe({ OTHER, searching = true })
  eq(describe({ window(101, ""), OTHER })[101].title, "gsuite", "kept while windowd searches")
  describe({ OTHER })
  eq(describe({ window(101, "") })[101].title, "", "forgotten once its list lacks it")
end)

test("other apps' windows are left out", function()
  local info = loadFresh()({ { id = 1, title = "Inbox", appBundleId = "com.example.mail", appName = "Mail" } })
  eq(next(info), nil, "nothing described")
end)

h.finish()
