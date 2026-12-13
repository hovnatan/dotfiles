-- chrome_tabs.lua's /action receiver: what an extension says it did goes into
-- the chrome_tabs log, one line each. Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local eq, test = h.eq, h.test
local loadFresh = require("chrome_tabs_doubles").loadFresh

local HEADERS = { origin = "chrome-extension://abcdefghijklmnop", ["Content-Type"] = "application/json" }

local function action(overrides)
  local data = { version = 1, message = "tab 9 (window 3, opener 5): moved to the rightmost edge" }
  for key, value in pairs(overrides or {}) do
    data[key] = value
  end
  return data
end

test("an action the new_tabs extension posts is logged under its name", function()
  local mod, world = loadFresh({ jsonDecodeMap = { ["an action"] = action() } })
  local body, code = mod.handleRequest("POST", "/action", HEADERS, "an action")
  eq(code, 200, "accepted")
  eq(body, '{"ok":true}', "200 body")
  eq(world.logs[#world.logs], "new_tabs: tab 9 (window 3, opener 5): moved to the rightmost edge", "the log line")

  local _, webCode = mod.handleRequest("POST", "/action", { Origin = "https://evil.example" }, "an action")
  eq(webCode, 403, "a web page cannot write to the log")
end)

test("an action that is not one line is turned away, saying why", function()
  local mod, world = loadFresh()
  local function refused(overrides, why)
    local before = #world.logs
    local accepted, err = mod.logAction(action(overrides))
    eq(accepted, nil, why .. " refused")
    eq(#world.logs, before, why .. " not logged")
    return err
  end
  assert(refused({ message = "one\ntwo" }, "two lines"):find("one line of 1 to 500 bytes", 1, true))
  assert(refused({ message = "" }, "an empty message"):find("one line of 1 to 500 bytes", 1, true))
  assert(refused({ message = string.rep("x", 501) }, "a long message"):find("one line of 1 to 500 bytes", 1, true))
  assert(refused({ version = 2 }, "another version"):find("unsupported action version: 2", 1, true))
  assert(refused({ extra = true }, "an unknown field"):find("unknown field: extra", 1, true))

  local mod2, world2 = loadFresh({ jsonDecodeMap = { ["two lines"] = action({ message = "one\ntwo" }) } })
  local _, code = mod2.handleRequest("POST", "/action", HEADERS, "two lines")
  eq(code, 400, "and over HTTP it is a 400")
  assert(world2.logs[#world2.logs]:find("http rejected (400)", 1, true), "which is logged")
end)

h.finish()
