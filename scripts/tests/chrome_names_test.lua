-- chrome_names.lua through chrome_names_server.lua: what the HUD extension asks
-- for over HTTP, and how the names are read and set. Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local eq, test = h.eq, h.test
local doubles = require("chrome_names_doubles")

local NAMES = { { "1", "backend" }, { "2", "" } }
local HEADERS = { origin = "chrome-extension://abcdefghijklmnop", ["Content-Type"] = "application/json" }

-- A fresh chrome_names_server.lua, with post(path, data) -> its answer, status.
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

test("a request is refused on another path or method, or from a page, or not in JSON", function()
  local mod = doubles.loadFresh()
  local function statusOf(method, path, headers)
    local _, status = mod.handleRequest(method, path, headers, "not json")
    return status
  end
  eq(statusOf("POST", "/other", HEADERS), 404, "unknown path")
  eq(statusOf("GET", "/names", HEADERS), 405, "GET")
  eq(statusOf("POST", "/names", { Origin = "https://evil.example" }), 403, "a web page")
  eq(statusOf("POST", "/names", { origin = HEADERS.origin, ["content-type"] = "text/plain" }), 415, "a type not JSON")
  eq(statusOf("POST", "/names", HEADERS), 400, "nor by its body")
end)

test("the server listens on loopback alone, once, until shutdown", function()
  local prevStopped = false
  local mod, world = doubles.loadFresh({
    prevShutdown = function()
      prevStopped = true
    end,
  })
  mod.start()
  mod.start()
  eq(#world.servers, 1, "a second start makes no other")
  local srv = world.servers[1]
  eq(srv.interface, "127.0.0.1", "bound to loopback")
  eq(srv.port, 47891, "its port")
  eq(srv.started, true, "started")
  local body, code, headers = srv.callback("POST", "/names", HEADERS, "bad")
  eq(code, 400, "the callback gives the status")
  eq(body.error, "invalid json", "the body")
  eq(headers["Content-Type"], "application/json", "and the headers")
  _G.hs.shutdownCallback()
  eq(srv.stopped, true, "stopped")
  eq(prevStopped, true, "the shutdown callback before it runs too")
end)

h.finish()
