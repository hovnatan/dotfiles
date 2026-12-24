-- Chrome's window names over loopback HTTP, for chrome_extensions/hud/, which can
-- neither read nor set them itself: chrome_names.lua does.
--
--   POST 127.0.0.1:47891/names         { window, name } names it; {} reads them all
--                                      -> { ticket }
--   POST 127.0.0.1:47891/names/result  { ticket } -> { ended, error, windows }
local M = {}

local HOST = "127.0.0.1"
local PORT = 47891
-- chrome_extensions/hud/window_names.mjs, held to these by
-- scripts/tests/chrome_hud_window_names_test.mjs.
local NAMES_PATH = "/names"
local NAMES_RESULT_PATH = "/names/result"
local NAMES_VERSION = 3
-- "or nil" is a field left out when there is nothing to say.
local NAMES_FIELDS = { version = "number", window = "number or nil", name = "string or nil" }
local NAMES_RESULT_FIELDS = { version = "number", ticket = "string" }

local MAX_BODY_BYTES = 1024 * 1024
local JSON_HEADERS = { ["Content-Type"] = "application/json" }

local log
log, M.logDir = require("event_log").new("chrome_names", { console = false })
local fail, guarded = require("failure").new("chrome_names", log)
local names = require("chrome_names").new(log, fail, guarded)

local server = nil

local function checkFields(tbl, fields, label)
  if type(tbl) ~= "table" then
    return nil, label .. " must be an object"
  end
  for key in pairs(tbl) do
    if not fields[key] then
      return nil, string.format("%s has unknown field: %s", label, tostring(key))
    end
  end
  for key, kind in pairs(fields) do
    if not kind:find(type(tbl[key]), 1, true) then
      return nil, string.format("%s.%s must be a %s", label, key, kind)
    end
  end
  return true
end

local function checkNamesRequest(data, fields, label)
  local ok, err = checkFields(data, fields, label)
  if ok and data.version ~= NAMES_VERSION then
    return nil, string.format("unsupported %s version: %s", label, tostring(data.version))
  end
  return ok, err
end

-- Starts a read of the window names, once it has given window `window` the name
-- `name` where those are sent. It takes a moment, and an answer cannot wait: the
-- ticket is for asking after it.
local function askNames(data)
  local ok, err = checkNamesRequest(data, NAMES_FIELDS, "names")
  if not ok then
    return nil, err
  end
  return names.request(data.window, data.name)
end

local function tellNames(data)
  local ok, err = checkNamesRequest(data, NAMES_RESULT_FIELDS, "names result")
  if not ok then
    return nil, err
  end
  return names.result(data.ticket)
end

-- Each takes the decoded body and returns the answer, or nil and what is wrong
-- with it.
local RECEIVERS = {
  [NAMES_PATH] = askNames,
  [NAMES_RESULT_PATH] = tellNames,
}

local function headerValue(headers, wanted)
  if type(headers) ~= "table" then
    return nil
  end
  local target = wanted:lower()
  for k, v in pairs(headers) do
    if type(k) == "string" and k:lower() == target then
      return v
    end
  end
  return nil
end

local function reject(status, err, fmt, ...)
  log("http rejected (%d): %s", status, string.format(fmt, ...))
  return hs.json.encode({ ok = false, error = err }), status, JSON_HEADERS
end

function M.handleRequest(method, path, headers, body)
  local receive = RECEIVERS[path]
  if not receive then
    return reject(404, "not found", "%s %s", tostring(method), tostring(path))
  end
  if method ~= "POST" then
    return reject(405, "method not allowed", "%s %s", tostring(method), tostring(path))
  end
  local origin = headerValue(headers, "Origin")
  if type(origin) ~= "string" or origin:sub(1, 19) ~= "chrome-extension://" then
    return reject(403, "forbidden origin", "invalid origin %q", tostring(origin))
  end
  local contentType = headerValue(headers, "Content-Type")
  local mediaType = type(contentType) == "string" and contentType:lower():match("^%s*([^;%s]+)") or nil
  if mediaType ~= "application/json" then
    return reject(415, "unsupported media type", "invalid content-type %q", tostring(contentType))
  end
  local ok, decoded = pcall(hs.json.decode, body)
  if not ok then
    return reject(400, "invalid json", "invalid JSON body")
  end
  local answer, err = receive(decoded)
  if not answer then
    return reject(400, err, "%s (%s)", err, origin)
  end
  return hs.json.encode(answer), 200, JSON_HEADERS
end

function M.start()
  if server then
    return
  end
  local srv = assert(hs.httpserver.new(false, false), "chrome_names_server: could not create httpserver")
  srv:setInterface(HOST)
  srv:setPort(PORT)
  srv:maxBodySize(MAX_BODY_BYTES)
  srv:setCallback(function(method, path, headers, body)
    local resBody, status, resHeaders
    local ok = guarded(function()
      resBody, status, resHeaders = M.handleRequest(method, path, headers, body)
    end)
    if not ok then
      return '{"ok":false,"error":"internal error"}', 500, JSON_HEADERS
    end
    return resBody, status, resHeaders
  end)
  assert(srv:start(), string.format("chrome_names_server: could not start httpserver on %s:%d", HOST, PORT))
  server = srv
  log("listening on http://%s:%d%s and %s", HOST, PORT, NAMES_PATH, NAMES_RESULT_PATH)

  require("shutdown").add(function()
    names.stop()
    srv:stop()
    log("stopped server on %s:%d", HOST, PORT)
  end)
end

return M
