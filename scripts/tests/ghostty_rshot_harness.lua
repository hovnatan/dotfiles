-- What the ghostty_rshot tests share: the event log, eq, test, and a fake PNG.
-- Each test file requires this, with the repo path and the event log's as its
-- arguments (ghostty_rshot_test.sh).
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

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

local function makePng(w, h)
  local function u32(n)
    local b4 = n % 256
    n = math.floor(n / 256)
    local b3 = n % 256
    n = math.floor(n / 256)
    local b2 = n % 256
    n = math.floor(n / 256)
    local b1 = n % 256
    return string.char(b1, b2, b3, b4)
  end
  return "\137PNG\r\n\26\n" .. u32(13) .. "IHDR" .. u32(w) .. u32(h) .. "fake-png-body"
end

local function fileExists(path)
  local f = io.open(path, "rb")
  if f then
    f:close()
    return true
  end
  return false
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

-- The last lines of a test file: how many failed, and the exit status.
local function finish()
  scenario = "summary"
  note("%d failed", failures)
  os.exit(failures == 0 and 0 or 1)
end

return { note = note, eq = eq, test = test, makePng = makePng, fileExists = fileExists, finish = finish }
