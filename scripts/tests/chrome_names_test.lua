-- chrome_names.lua through chrome_tabs.lua: a window given a name (Window > Name
-- Window) is titled by it, and still found among the reported ones, whose tab
-- titles are all the extension knows. Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, test = h.eq, h.test
local doubles = require("chrome_tabs_doubles")
local makeWindow = d.snapshotWindow

local function titled(id, title)
  return doubles.makeWindowdChrome({ id = id, title = title })
end
local NAMED = titled(101, "backend - Google Chrome - Alice")
local PLAIN = titled(102, "Docs - Google Chrome - Alice")
local NAMES = { { "1", "backend" }, { "2", "" } }

-- Window 1 sounds in a tab behind, and 2 is silent.
local function reported(windows)
  local mod, world = doubles.loadFresh({ jsonDecodeMap = { names = NAMES, none = {} } })
  assert(mod.updateSnapshot(d.snapshot("prof-a", windows or {
    makeWindow({ id = 1, activeTabTitle = "PR #42", anyTabAudible = true }),
    makeWindow({ id = 2, activeTabTitle = "Docs" }),
  })))
  return mod, world
end

test("a named window goes by its name at once, and has its sound from the next opening on", function()
  local mod, world = reported()
  local info = mod.describe({ NAMED, PLAIN })
  eq(info[101].title, "backend", "its name")
  eq(info[101].profile, "Alice", "its profile")
  eq(info[101].media, nil, "not yet known to sound")
  eq(#world.tasks, 1, "the names are being read")
  eq(world.tasks[1].path, "/usr/bin/osascript", "by a process of its own")
  mod.describe({ NAMED, PLAIN })
  eq(#world.tasks, 1, "once at a time")

  world.tasks[1].finish(0, "names", "")
  info = mod.describe({ NAMED, PLAIN })
  eq(info[101].media, "audio", "found by its name")
  eq(info[102].media, nil, "the other as before")
  eq(mod.status().links["101"].window, 1, "and remembered")
  eq(#world.tasks, 1, "nothing left to read them for")

  info = mod.describe({ titled(101, "api - Google Chrome - Alice"), PLAIN })
  eq(info[101].title, "api", "renamed")
  eq(info[101].media, "audio", "and known still")
  eq(#world.tasks, 1, "with no read")
end)

test("a profile whose only window is named is bound once the names are read", function()
  local mod, world = reported({ makeWindow({ id = 1, activeTabTitle = "PR #42", anyTabAudible = true }) })
  mod.describe({ NAMED })
  world.tasks[1].finish(0, "names", "")
  eq(mod.describe({ NAMED })[101].media, "audio", "matched")
  eq(mod.status().bindings["prof-a"], "Alice", "bound")
  eq(mod.describe({ titled(101, "Google Chrome") })[101].title, "backend", "with no title it goes by its name")
end)

test("the names are not read for a window no extension reports", function()
  local mod, world = reported({ makeWindow({ id = 2, activeTabTitle = "Docs" }) })
  mod.describe({ PLAIN, titled(103, "New Tab - Google Chrome (Incognito)") })
  eq(#world.tasks, 0, "every reported window is found")
end)

test("names that cannot be read are an alert that says what to do, and are tried again", function()
  local mod, world = reported()
  mod.describe({ NAMED, PLAIN })
  world.tasks[1].finish(1, "", "execution error: Error: Not authorized to send Apple events (-1743)\n")
  eq(#world.alerts, 1, "one alert")
  assert(world.alerts[1]:find("Not authorized", 1, true), "with the reason: " .. world.alerts[1])
  assert(world.alerts[1]:find("Privacy & Security > Automation", 1, true), "and the remedy: " .. world.alerts[1])
  eq(mod.describe({ NAMED, PLAIN })[101].title, "backend", "the window has its name all the same")
  eq(#world.tasks, 2, "the next opening tries again")
end)

test(
  "a read that did not help is not repeated until the windows left over change, regardless of focus order",
  function()
    local other = titled(103, "frontend - Google Chrome - Alice")
    local mod, world = reported({
      makeWindow({ id = 1, activeTabTitle = "PR #42", anyTabAudible = true }),
      makeWindow({ id = 2, activeTabTitle = "Docs" }),
      makeWindow({ id = 3, activeTabTitle = "Issues" }),
    })
    mod.describe({ NAMED, other, PLAIN })
    world.tasks[1].finish(0, "none", "")
    mod.describe({ other, NAMED, PLAIN })
    eq(#world.tasks, 1, "focus reordering leaves the same unmatched windows")
    mod.describe({ titled(101, "api - Google Chrome - Alice"), other, PLAIN })
    eq(#world.tasks, 2, "it has another title")
  end
)

local HEADERS = { origin = "chrome-extension://abcdefghijklmnop", ["Content-Type"] = "application/json" }

-- A fresh chrome_tabs.lua, with post(path, data) -> its answer, status.
local function server()
  local bodies = { names = NAMES }
  local mod, world = doubles.loadFresh({ jsonDecodeMap = bodies })
  return function(path, data)
    data.version = data.version or 3
    bodies.body = data
    local answer, status = mod.handleRequest("POST", path, HEADERS, "body")
    return answer, status
  end,
    world,
    mod
end

test("the extension asks for the names, and asks after them until they are read", function()
  local post, world = server()
  local ticket = post("/names", {}).ticket
  eq(type(ticket), "string", "ticket is a string token")
  eq(post("/names/result", { ticket = ticket }).ended, false, "not yet")
  world.tasks[1].finish(0, "names", "")
  local result = post("/names/result", { ticket = ticket })
  eq(result.ended, true, "read")
  eq(result.error, nil, "with no error")
  eq(#result.windows .. result.windows[1].id .. result.windows[1].name, "11backend", "the one named window")
  eq(#world.tasks, 1, "asking after it reads nothing")
end)

test("a window is named in its turn with a naming label, and the names are read after it", function()
  local post, world = server()
  post("/names", {})
  local naming = post("/names", { window = 1, name = 'a "b"' }).ticket
  local after = post("/names", {}).ticket
  eq(post("/names", {}).ticket, after, "reads that wait are one")
  eq(#world.tasks, 1, "one at a time")
  eq(world.tasks[1].timeout, 180, "reads get the long Automation prompt timeout")
  world.tasks[1].finish(0, "names", "")
  eq(world.tasks[2].label, "naming Chrome window 1", "label distinguishes naming from reading")
  eq(world.tasks[2].timeout, 8, "renames get the bounded timeout")
  local args = world.tasks[2].args
  eq(args[#args - 1] .. "|" .. args[#args], '1|a "b"', "the id and name are arguments, not script")
  eq(post("/names/result", { ticket = naming }).ended, false, "the read before it does not end it")
  world.tasks[2].finish(1, "", "Can't get object.")
  local result = post("/names/result", { ticket = naming })
  assert(result.error:find("Can't get object.", 1, true), "what went wrong: " .. tostring(result.error))
  assert(post("/names/result", { ticket = naming }).error, "and again, to another that asks")
  assert(world.alerts[1]:find("Can't get object.", 1, true), "alerted too: " .. world.alerts[1])
  world.tasks[3].finish(0, "names", "")
  eq(post("/names/result", { ticket = after }).error, nil, "the next one is not the worse for it")
end)

test("an osascript that does not start, hangs or prints nonsense surfaces the cause, and the next one runs", function()
  local post, world = server()
  world.startFails = true
  local unstarted = post("/names", {}).ticket
  local err1 = post("/names/result", { ticket = unstarted }).error
  assert(err1 and err1:find("could not start", 1, true), "not started reason: " .. tostring(err1))
  local hung = post("/names", {}).ticket
  world.tasks[2].timeOut()
  local err2 = post("/names/result", { ticket = hung }).error
  assert(err2 and err2:find("took over 180s", 1, true), "hung reason: " .. tostring(err2))
  assert(err2:find("Is macOS asking", 1, true), "hung guidance: " .. tostring(err2))
  local garbled = post("/names", {}).ticket
  world.tasks[3].finish(0, "nonsense", "")
  assert(post("/names/result", { ticket = garbled }).error, "nonsense")
  local good = post("/names", {}).ticket
  world.tasks[4].finish(0, "names", "")
  eq(post("/names/result", { ticket = good }).error, nil, "names again")
end)

test("a queued rename expires after 8s so a rolled-back load cannot rename later", function()
  local post, world = server()
  local readTicket = post("/names", {}).ticket
  local renameTicket = post("/names", { window = 1, name = "gsuite" }).ticket
  world.now = world.now + 8
  local result = post("/names/result", { ticket = renameTicket })
  eq(result.ended, true, "expired on poll")
  assert(result.error:find("took over 8s", 1, true), "explains timeout: " .. tostring(result.error))
  world.tasks[1].finish(0, "names", "")
  eq(post("/names/result", { ticket = readTicket }).error, nil, "earlier read still succeeded")
  eq(#world.tasks, 1, "expired rename never ran osascript")

  -- A queued rename that nobody polled is also dropped when runNext reaches it,
  -- while a read behind it still runs with READ_TIMEOUT.
  post("/names", {})
  local unpolledRename = post("/names", { window = 1, name = "stale" }).ticket
  local trailingRead = post("/names", {}).ticket
  world.now = world.now + 10
  world.tasks[2].finish(0, "names", "")
  eq(#world.tasks, 3, "only the trailing read ran")
  eq(world.tasks[3].label, "reading Chrome's window names", "trailing read ran")
  eq(world.tasks[3].timeout, 180, "trailing read keeps full read timeout")
  assert(
    post("/names/result", { ticket = unpolledRename }).error:find("took over 8s", 1, true),
    "unpolled rename erred"
  )
  world.tasks[3].finish(0, "names", "")
  eq(post("/names/result", { ticket = trailingRead }).error, nil, "trailing read succeeded")

  -- A queued rename whose predecessor finished after 3s gets the 5s remaining.
  post("/names", {})
  post("/names", { window = 1, name = "quick" })
  world.now = world.now + 3
  world.tasks[4].finish(0, "names", "")
  eq(world.tasks[5].timeout, 5, "remaining budget passed to osascript")
end)

test("unknown or pre-reload tickets are rejected with 400", function()
  local post1, world1 = server()
  local oldTicket = post1("/names", { window = 1, name = "gsuite" }).ticket
  world1.tasks[1].finish(0, "names", "")

  -- Simulate Hammerspoon reload: new instance completes its own request first.
  local post2, world2 = server()
  local freshTicket = post2("/names", {}).ticket
  world2.tasks[1].finish(0, "names", "")
  eq(post2("/names/result", { ticket = freshTicket }).error, nil, "fresh ticket works")

  for label, ticket in pairs({
    ["pre-reload"] = oldTicket,
    ["unknown"] = "bogus-1",
    ["empty"] = "",
  }) do
    local answer, status = post2("/names/result", { ticket = ticket })
    eq(status, 400, label .. " ticket rejected")
    assert(answer.error:find("unknown names ticket", 1, true), label .. ": " .. tostring(answer.error))
  end

  local answer, status = post2("/names/result", { ticket = 1 })
  eq(status, 400, "non-string ticket rejected")
  assert(answer.error:find("must be a string", 1, true), tostring(answer.error))
end)

test("shutdown cancels an in-flight osascript job", function()
  local post, world, mod = server()
  mod.start()
  post("/names", {})
  eq(world.tasks[1].running, true, "task running before shutdown")
  _G.hs.shutdownCallback()
  eq(world.tasks[1].running, false, "task stopped on shutdown")
  eq(world.tasks[1].terminated, true, "task terminated on shutdown")
end)

test("what is no window or name is turned away, saying why", function()
  local post, world = server()
  for why, data in pairs({
    ["one line of 1 to 200 bytes"] = { window = 7, name = "a\nb" },
    ["must be one line"] = { window = 7, name = "" },
    ["window's name must be"] = { window = 7 },
    ["must be a window id"] = { window = 7.5, name = "a" },
    ["names.window must"] = { name = "a" },
    ["unsupported names version: 2"] = { version = 2 },
  }) do
    local answer, status = post("/names", data)
    eq(status, 400, why)
    assert(answer.error:find(why, 1, true), why .. ": " .. tostring(answer.error))
  end
  eq(#world.tasks, 0, "with nothing run")
end)

h.finish()
