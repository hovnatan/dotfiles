-- shortcuts_registry.lua against a double of hs.hotkey:
--
--   bind / register / keysFor / list --> key text, grouping + live fallback
--
-- Runs under plain Lua in CI on Linux and macOS.
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local world

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

-- A registry with nothing in it yet.
local function load()
  world = { failBind = false }
  package.loaded.shortcuts_registry = nil
  _G.hs = {
    hotkey = {
      bind = function(mods, key)
        if world.failBind then
          return nil
        end
        return { mods = mods, key = key }
      end,
    },
  }
  return require("shortcuts_registry")
end

local failures = 0
local function test(name, fn)
  scenario = name
  local ok, err = pcall(fn)
  if ok then
    note("PASS")
  else
    failures = failures + 1
    note("FAIL: %s", tostring(err))
  end
end

test("bind writes keys with modifiers in macOS order and key casing", function()
  local reg = load()
  local function keys(mods, key)
    local id = table.concat(mods, "+") .. "+" .. key
    reg.bind(mods, key, { id = id, group = "G", desc = "d" }, function() end)
    return reg.keysFor(id)
  end
  eq(keys({ "alt" }, "m"), "⌥M", "alt+m")
  eq(keys({ "alt" }, "/"), "⌥/", "alt+/")
  eq(keys({ "cmd", "shift", "ctrl", "alt" }, "escape"), "⌃⌥⇧⌘Esc", "all mods + escape")
  eq(keys({ "command", "option" }, "f5"), "⌥⌘F5", "aliases + f-key")
  local ok = pcall(reg.bind, { "hyper" }, "a", { group = "G", desc = "d" }, function() end)
  assert(not ok, "unknown modifier must fail loudly")
end)

test("register validates required fields; keysFor finds an entry by its unique id", function()
  local reg = load()
  reg.register({ id = "rshot", group = "Ghostty", keys = "⌃V", desc = "Upload clipboard image" })
  eq(reg.keysFor("rshot"), "⌃V", "keysFor")
  local ok = pcall(reg.register, { id = "rshot", group = "Ghostty", keys = "⌃B", desc = "x" })
  assert(not ok, "a second entry with the same id must fail loudly")
  ok = pcall(reg.keysFor, "missing")
  assert(not ok, "keysFor an unknown id must fail loudly")
  ok = pcall(reg.register, { group = "Ghostty", keys = "", desc = "x" })
  assert(not ok, "empty keys must fail loudly")
end)

test("bind skips registration when hs.hotkey.bind returns nil", function()
  local reg = load()
  world.failBind = true
  local hk = reg.bind({ "alt" }, "9", { group = "Global", desc = "Break" }, function() end)
  eq(hk, nil, "failed bind returns nil")
  eq(#reg.list({}), 0, "failed bind not registered")
end)

test("list orders groups by first registration and appends unbound live hotkeys under Other", function()
  local reg = load()
  reg.register({ group = "Dock", keys = "Click active icon", desc = "Cycle windows" })
  reg.register({ group = "Apps", keys = "⌥1", desc = "Chrome" })
  reg.register({ group = "Custom", keys = "⌘K", desc = "Custom action" })
  local mic = reg.bind({ "alt" }, "m", { group = "Global", desc = "Mic mute" }, function() end)

  local groups = reg.list({
    mic, -- bound through bind()
    { idx = "⌃⌘L", msg = "⌃⌘L: Local private hotkey" }, -- unregistered with msg
    { idx = "⌥X", msg = "" }, -- unregistered without msg
  })
  eq(#groups, 5, "Dock, Apps, Custom, Global, Other")
  eq(groups[1].name, "Dock", "1st group")
  eq(groups[2].name, "Apps", "2nd group")
  eq(groups[3].name, "Custom", "3rd group")
  eq(groups[4].name, "Global", "4th group")
  eq(groups[5].name, "Other", "5th group")
  eq(#groups[5].items, 2, "only unregistered hotkeys in Other")
  eq(groups[5].items[1].keys, "⌃⌘L", "unregistered key 1")
  eq(groups[5].items[1].desc, "Local private hotkey", "prefix stripped from msg")
  eq(groups[5].items[2].keys, "⌥X", "unregistered key 2")
  eq(groups[5].items[2].desc, "(unlabeled hotkey)", "fallback description")
end)

if failures > 0 then
  note("FAILED: %d scenario(s)", failures)
  os.exit(1)
end
note("ALL PASSED")
