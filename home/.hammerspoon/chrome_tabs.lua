-- Snapshots of Chrome's windows pushed by chrome_extensions/hud/ over loopback
-- HTTP, so the HUD can mark windows playing sound in any tab, not the one in
-- front alone, and knows a window Chrome gives no title for.
--
--   Chrome extension (per profile) --POST 127.0.0.1:47891/snapshot--> here
--   hud_rows.lua --describe(windows)--> window id -> { title, profile, media }
--
-- The hud extension opens a set of tabs as a window of a given name, or brings
-- forward the one that has it (window_sets.mjs), and has the names read, and
-- sets one, at /names and /names/result.
--
-- A window's title is its name where it was given one (Window > Name Window),
-- else its tab's, and Chrome gives windowd that itself. The names are read here
-- (chrome_names.lua) only to find a named window among the reported ones, whose
-- tab titles are all the extension knows: when an opening leaves windows over,
-- for the next one.
-- Snapshots, and the profile bindings and window links learned from them
-- (chrome_tabs_match.lua), outlive a reload in hs.settings, written at shutdown
-- and when one is learned: a snapshot changes with every tab switch, and a
-- write is about 2 ms (2026-12-09).
local match = require("chrome_tabs_match")

local M = {}

-- chrome_extensions/hud/snapshot.mjs has the same endpoint and fields;
-- scripts/tests/chrome_hud_extension_test.mjs holds the two together.
local HOST = "127.0.0.1"
local PORT = 47891
local SNAPSHOT_PATH = "/snapshot"
local SNAPSHOT_VERSION = 4
-- chrome_extensions/hud/window_names.mjs, held to these by
-- scripts/tests/chrome_hud_window_names_test.mjs.
local NAMES_PATH = "/names"
local NAMES_RESULT_PATH = "/names/result"
local NAMES_VERSION = 2
-- "or nil" is a field left out when there is nothing to say.
local NAMES_FIELDS = { version = "number", window = "number or nil", name = "string or nil" }
local NAMES_RESULT_FIELDS = { version = "number", ticket = "number" }
local MAX_NAME_BYTES = 200

local SNAPSHOT_FIELDS = { version = "number", profileKey = "string", sentAt = "number", windows = "table" }
local WINDOW_FIELDS = {
  id = "number",
  incognito = "boolean",
  minimized = "boolean",
  fullscreen = "boolean",
  focused = "boolean",
  activeTabTitle = "string",
  activeTabAudible = "boolean",
  anyTabAudible = "boolean",
}
-- One of chrome_tabs_match.lua's links.
local LINK_FIELDS = { window = "number", profile = "string or nil" }

local SETTINGS_KEY = "chrome_tabs.state"
local MAX_BODY_BYTES = 1024 * 1024
local PROFILE_TTL_MS = 7 * 24 * 3600 * 1000
-- The newest few are kept, which also bounds chrome_tabs_match.lua's search over
-- every pairing of them.
local MAX_PROFILES = 6
local JSON_HEADERS = { ["Content-Type"] = "application/json" }

local log
log, M.logDir = require("event_log").new("chrome_tabs", { console = false })
local fail, guarded = require("failure").new("chrome_tabs", log)
local names = require("chrome_names").new(log, fail, guarded)

local server = nil
local state = { profiles = {}, bindings = {}, links = {} }
local loggedNotes = ""
-- The windows left over that the names were last read for.
local namesReadFor = nil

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

local function isDenseArray(tbl)
  local count = #tbl
  for k in pairs(tbl) do
    if type(k) ~= "number" or k < 1 or k > count or math.floor(k) ~= k then
      return false
    end
  end
  return true
end

-- `data` itself when it is a snapshot, else nil and what is wrong with it.
function M.validateSnapshot(data)
  local ok, err = checkFields(data, SNAPSHOT_FIELDS, "snapshot")
  if not ok then
    return nil, err
  end
  if data.version ~= SNAPSHOT_VERSION then
    return nil,
      string.format(
        "unsupported snapshot version: %s from profile %s; reload HUD Windows in that profile's chrome://extensions",
        tostring(data.version),
        data.profileKey:sub(1, 8)
      )
  end
  if data.profileKey == "" then
    return nil, "snapshot.profileKey must be a non-empty string"
  end
  if not isDenseArray(data.windows) then
    return nil, "snapshot.windows must be a dense array"
  end
  for i, w in ipairs(data.windows) do
    local label = string.format("snapshot.windows[%d]", i)
    ok, err = checkFields(w, WINDOW_FIELDS, label)
    if not ok then
      return nil, err
    end
  end
  return data
end

local function listWindows(windows)
  local ids = {}
  for _, w in ipairs(windows) do
    table.insert(ids, w.id .. (w.incognito and "(incog)" or ""))
  end
  return table.concat(ids, ", ")
end

local function saveState()
  hs.settings.set(SETTINGS_KEY, state)
end

local function pruneProfiles()
  local cutoffMs = math.floor(hs.timer.secondsSinceEpoch() * 1000) - PROFILE_TTL_MS
  local newestFirst = {}
  for pk in pairs(state.profiles) do
    table.insert(newestFirst, pk)
  end
  table.sort(newestFirst, function(a, b)
    return state.profiles[a].sentAt > state.profiles[b].sentAt
  end)
  for i, pk in ipairs(newestFirst) do
    if i > MAX_PROFILES or state.profiles[pk].sentAt < cutoffMs then
      log("dropped profile %s, sent %d", pk:sub(1, 8), state.profiles[pk].sentAt)
      state.profiles[pk] = nil
      state.bindings[pk] = nil
    end
  end
end

-- An extension installed anew sends under a new profileKey. The old one's
-- snapshot, which has a window of `snap`'s, is out of date from then on.
local function replaceOldKey(snap)
  local ids = {}
  for _, w in ipairs(snap.windows) do
    ids[w.id] = true
  end
  for pk, old in pairs(state.profiles) do
    for _, w in ipairs(pk ~= snap.profileKey and old.windows or {}) do
      if ids[w.id] then
        log("profile %s sends as %s now", pk:sub(1, 8), snap.profileKey:sub(1, 8))
        state.bindings[snap.profileKey] = state.bindings[snap.profileKey] or state.bindings[pk]
        state.profiles[pk], state.bindings[pk] = nil, nil
        break
      end
    end
  end
end

function M.updateSnapshot(data)
  local snap, err = M.validateSnapshot(data)
  if not snap then
    return nil, err
  end
  local prev = state.profiles[snap.profileKey]
  state.profiles[snap.profileKey] = snap
  replaceOldKey(snap)
  pruneProfiles()
  -- The tab in front changes far more often than the windows do.
  local listed = listWindows(snap.windows)
  if not prev or listWindows(prev.windows) ~= listed then
    log("snapshot profile=%s windows=%d [%s]", snap.profileKey:sub(1, 8), #snap.windows, listed)
  end
  return snap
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
  local id, name = data.window, data.name
  if id == nil and name == nil then
    return { ok = true, ticket = names.ask() }
  end
  if not math.tointeger(id) then
    return nil, "names.window must be a window id"
  end
  if not name or name == "" or #name > MAX_NAME_BYTES or name:find("%c") then
    return nil, string.format("a window's name must be one line of 1 to %d bytes", MAX_NAME_BYTES)
  end
  return { ok = true, ticket = names.ask({ id = math.tointeger(id), name = name }) }
end

local function tellNames(data)
  local ok, err = checkNamesRequest(data, NAMES_RESULT_FIELDS, "names result")
  if not ok then
    return nil, err
  end
  local outcome = names.outcome(data.ticket)
  if not outcome then
    return { ok = true, ended = false }
  end
  local windows = {}
  for id, name in pairs(names.byId) do
    table.insert(windows, { id = id, name = name })
  end
  return { ok = true, ended = true, error = outcome.error, windows = windows }
end

local function takeSnapshot(data)
  local snap, err = M.updateSnapshot(data)
  return snap and { ok = true }, err
end

-- Each takes the decoded body and returns the answer, or nil and what is wrong
-- with it.
local RECEIVERS = {
  [SNAPSHOT_PATH] = takeSnapshot,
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

-- Each of windowd's Chrome `windows` by id: its `title` and `profile` suffix
-- (or nil) as chrome.parseWindowTitle reads them and its `media` state
-- ("camera", "mic", "audio" or nil). A recording shows over sound, as in
-- Chrome's own title.
function M.describe(windows)
  local parsed = match.parse(windows)
  local matches, learned, notes, links, leftOver =
    match.match(parsed, state.profiles, names.byId, state.bindings, state.links, windows.searching)
  if leftOver and (leftOver ~= namesReadFor or names.error) then
    namesReadFor = leftOver
    names.ask()
  end

  local news = false
  for pk, bucket in pairs(learned) do
    if state.bindings[pk] ~= bucket then
      state.bindings[pk] = bucket
      news = true
      log("bound profile %s -> %q", pk:sub(1, 8), bucket)
    end
  end
  for id, link in pairs(links) do
    local known = state.links[id]
    if not known or known.window ~= link.window or known.profile ~= link.profile then
      news = true
      log("linked window %s -> Chrome's %d", id, link.window)
    end
  end
  state.links = links
  if news then
    saveState()
  end

  -- A standing tie comes back at every HUD opening.
  local joined = table.concat(notes, "\n")
  if joined ~= loggedNotes then
    loggedNotes = joined
    for _, note in ipairs(notes) do
      log("%s", note)
    end
  end

  local described = {}
  for _, window in ipairs(parsed) do
    local found = matches[window.id] or {}
    described[window.id] = {
      title = found.title or window.title,
      profile = found.profile or window.profile,
      media = window.media or (found.audible and "audio") or nil,
    }
  end
  return described
end

function M.status()
  local profileCount, windowCount = 0, 0
  for _, snap in pairs(state.profiles) do
    profileCount = profileCount + 1
    windowCount = windowCount + #snap.windows
  end
  return {
    running = server ~= nil,
    host = HOST,
    port = PORT,
    profiles = profileCount,
    windows = windowCount,
    bindings = state.bindings,
    links = state.links,
  }
end

local function restoreState()
  local saved = hs.settings.get(SETTINGS_KEY)
  if saved == nil then
    return
  end
  local function corrupt(what)
    fail(
      string.format(
        "saved state %s. Clear it with: hs -q -c 'hs.settings.clear(\"%s\")', then reload",
        what,
        SETTINGS_KEY
      )
    )
  end
  if type(saved) ~= "table" or type(saved.profiles) ~= "table" or type(saved.bindings) ~= "table" then
    corrupt("is malformed")
  end
  for pk, raw in pairs(saved.profiles) do
    if type(raw) == "table" and type(raw.version) == "number" and raw.version ~= SNAPSHOT_VERSION then
      -- Saved before the fields changed. Its binding stays: the extension,
      -- once reloaded, sends anew under the same profileKey.
      log(
        "dropped saved profile %s: snapshot version %s, not %d",
        tostring(pk):sub(1, 8),
        tostring(raw.version),
        SNAPSHOT_VERSION
      )
      saved.profiles[pk] = nil
    else
      local snap, err = M.validateSnapshot(raw)
      if not snap or snap.profileKey ~= pk then
        corrupt(string.format("profile %s is invalid (%s)", tostring(pk), tostring(err or "profileKey mismatch")))
      end
    end
  end
  for pk, bucket in pairs(saved.bindings) do
    if type(pk) ~= "string" or type(bucket) ~= "string" then
      corrupt(string.format("binding %s is invalid", tostring(pk)))
    end
  end
  -- None in a state saved before 2026-12-16.
  local links = saved.links or {}
  for id, link in pairs(links) do
    local ok, err = checkFields(link, LINK_FIELDS, "link")
    if type(id) ~= "string" or not ok then
      corrupt(string.format("link %s is invalid (%s)", tostring(id), tostring(err or "its id must be a string")))
    end
  end
  state = { profiles = saved.profiles, bindings = saved.bindings, links = links }
  pruneProfiles()
end

function M.start()
  if server then
    return
  end
  restoreState()
  local srv = assert(hs.httpserver.new(false, false), "chrome_tabs: could not create httpserver")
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
  assert(srv:start(), string.format("chrome_tabs: could not start httpserver on %s:%d", HOST, PORT))
  server = srv
  log(
    "listening on http://%s:%d%s, %s and %s (restored %d profile(s))",
    HOST,
    PORT,
    SNAPSHOT_PATH,
    NAMES_PATH,
    NAMES_RESULT_PATH,
    M.status().profiles
  )

  require("shutdown").add(function()
    saveState()
    srv:stop()
    log("stopped server on %s:%d", HOST, PORT)
  end)
end

return M
