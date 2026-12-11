-- chrome_tabs.lua and chrome_tabs_match.lua: schema validation, HTTP receiver,
-- profile/window matching, hs.settings persistence, and httpserver lifecycle.
-- Runs under plain Lua.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local note, eq, test = h.note, h.eq, h.test
local match = require("chrome_tabs_match")

local function matchWindows(windows, profiles, bindings)
  return match.match(match.parse(windows), profiles, bindings)
end

local makeWindow, makeSnapshot = d.snapshotWindow, d.snapshot

local function makeWindowdChrome(opts)
  return {
    id = opts.id,
    title = opts.title,
    appBundleId = "com.google.Chrome",
    appName = "Google Chrome",
    isMinimized = opts.isMinimized or false,
    isFullscreen = opts.isFullscreen or false,
    isCurrent = opts.isCurrent or false,
  }
end

local function loadFresh(opts)
  opts = opts or {}
  local world = {
    now = opts.now or 1700000001,
    settings = opts.settings or {},
    alerts = {},
    logs = {},
    servers = {},
    jsonDecodeMap = opts.jsonDecodeMap or {},
  }

  for _, name in ipairs({ "chrome_tabs", "chrome", "event_log", "failure", "toast" }) do
    package.loaded[name] = nil
  end
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          local msg = string.format(fmt, ...)
          table.insert(world.logs, msg)
          note("chrome_tabs: %s", msg)
        end,
          "/logs/chrome_tabs"
      end,
    }
  end
  package.preload.toast = function()
    return {
      show = function(msg)
        table.insert(world.alerts, msg)
      end,
    }
  end

  _G.hs = {
    timer = {
      secondsSinceEpoch = function()
        return world.now
      end,
    },
    settings = {
      get = function(key)
        return world.settings[key]
      end,
      set = function(key, val)
        world.settings[key] = val
        world.settingsWrites = (world.settingsWrites or 0) + 1
      end,
    },
    json = {
      decode = function(body)
        if world.jsonDecodeMap[body] ~= nil then
          return world.jsonDecodeMap[body]
        end
        error("bad json")
      end,
    },
    httpserver = {
      new = function(ssl, bonjour)
        local srv = { ssl = ssl, bonjour = bonjour, started = false, stopped = false }
        function srv:setInterface(v)
          self.interface = v
          return self
        end
        function srv:setPort(v)
          self.port = v
          return self
        end
        function srv:maxBodySize(v)
          self.maxBody = v
          return self
        end
        function srv:setCallback(fn)
          self.callback = fn
          return self
        end
        function srv:start()
          self.started = true
          return self
        end
        function srv:stop()
          self.stopped = true
          return self
        end
        table.insert(world.servers, srv)
        return srv
      end,
    },
    shutdownCallback = opts.prevShutdown,
  }

  return require("chrome_tabs"), world
end

test("validateSnapshot accepts valid payload and rejects unknown fields or bad types", function()
  local mod = loadFresh()
  local valid = makeSnapshot("prof-a", {
    makeWindow({ id = 1, activeTabTitle = "Docs", firstGroup = "gsuite" }),
  })
  local snap, err = mod.validateSnapshot(valid)
  assert(snap ~= nil, "valid snapshot accepted: " .. tostring(err))
  eq(snap.windows[1].firstGroup, "gsuite", "firstGroup preserved")

  local badUnknown = makeSnapshot("prof-a", {})
  badUnknown.extra = true
  local s1, e1 = mod.validateSnapshot(badUnknown)
  eq(s1, nil, "unknown top-level field rejected")
  assert(e1:find("unknown field", 1, true), "error names unknown field: " .. tostring(e1))

  local badWin = makeSnapshot("prof-a", { makeWindow({ id = 1 }) })
  badWin.windows[1].bogus = 123
  local s2, e2 = mod.validateSnapshot(badWin)
  eq(s2, nil, "unknown window field rejected")
  assert(e2:find("unknown field", 1, true), "error names unknown window field: " .. tostring(e2))

  local badEmptyGroup = makeSnapshot("prof-a", { makeWindow({ id = 1, firstGroup = "" }) })
  local s3, e3 = mod.validateSnapshot(badEmptyGroup)
  eq(s3, nil, "empty string firstGroup rejected")
  assert(e3:find("non-empty string", 1, true), "error explains empty firstGroup: " .. tostring(e3))

  local older = makeSnapshot("prof-a", { makeWindow({ id = 1 }) })
  older.version = 1
  local s4, e4 = mod.validateSnapshot(older)
  eq(s4, nil, "a snapshot of an older version rejected")
  assert(e4:find("unsupported snapshot version: 1", 1, true), "error names the version: " .. tostring(e4))

  local noAudio = makeSnapshot("prof-a", { makeWindow({ id = 1 }) })
  noAudio.windows[1].anyTabAudible = nil
  local s5, e5 = mod.validateSnapshot(noAudio)
  eq(s5, nil, "a window without anyTabAudible rejected")
  assert(e5:find("anyTabAudible must be a boolean", 1, true), "error names the field: " .. tostring(e5))
end)

test("handleRequest enforces method, path, chrome-extension origin, json content-type, and schema", function()
  local snap = makeSnapshot("prof-http", {
    makeWindow({ id = 1, activeTabTitle = "Inbox", firstGroup = "gsuite" }),
  })
  local mod, world = loadFresh({ jsonDecodeMap = { ['{"ok":1}'] = snap } })
  mod.start()

  local _, code = mod.handleRequest("POST", "/other", {}, "")
  eq(code, 404, "unknown path -> 404")

  _, code = mod.handleRequest("GET", "/snapshot", {}, "")
  eq(code, 405, "GET -> 405")

  _, code = mod.handleRequest("POST", "/snapshot", { Origin = "https://evil.example" }, '{"ok":1}')
  eq(code, 403, "web origin -> 403")

  _, code = mod.handleRequest(
    "POST",
    "/snapshot",
    { origin = "chrome-extension://abcdefghijklmnop", ["content-type"] = "text/plain" },
    '{"ok":1}'
  )
  eq(code, 415, "non-json content-type -> 415")

  _, code = mod.handleRequest(
    "POST",
    "/snapshot",
    { origin = "chrome-extension://abcdefghijklmnop", ["Content-Type"] = "application/json; charset=utf-8" },
    "not json"
  )
  eq(code, 400, "bad json -> 400")

  local body
  body, code = mod.handleRequest(
    "POST",
    "/snapshot",
    { origin = "chrome-extension://abcdefghijklmnop", ["Content-Type"] = "application/json; charset=utf-8" },
    '{"ok":1}'
  )
  eq(code, 200, "valid extension post -> 200")
  eq(body, '{"ok":true}', "200 body")
  eq(world.settingsWrites, nil, "a snapshot is not written to hs.settings as it arrives")
end)

test("matches first tab group when active tab is ungrouped, in another group, or carries tab-state suffix", function()
  local profiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 1, activeTabTitle = "New Tab", anyTabAudible = true, firstGroup = "gsuite" }),
      makeWindow({
        id = 2,
        activeTabTitle = "Meet - OKRs",
        activeTabAudible = true,
        anyTabAudible = true,
        activeTabGroup = "docs",
        firstGroup = "gsuite",
      }),
      makeWindow({ id = 3, activeTabTitle = "Dashboard", firstGroup = nil }),
    }),
  }
  local windows = {
    makeWindowdChrome({ id = 201, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({
      id = 202,
      title = "Meet - OKRs - Part of group docs - Camera and microphone recording - Google Chrome - Alice (alice@work.example)",
    }),
    makeWindowdChrome({ id = 203, title = "Dashboard - Google Chrome - Alice (alice@work.example)" }),
  }

  local matches, bindings = matchWindows(windows, profiles, {})
  assert(matches[201] ~= nil, "ungrouped active tab matched")
  eq(matches[201].firstGroup, "gsuite", "ungrouped active tab gets window's firstGroup")
  eq(matches[201].audible, true, "background tab audio carried from anyTabAudible")
  assert(matches[202] ~= nil, "tab with state suffix and second group matched")
  eq(matches[202].firstGroup, "gsuite", "second-group active tab still gets window's firstGroup")
  eq(matches[202].audible, true, "recording active tab carries audible state")
  assert(matches[203] ~= nil, "window with no tab group is explicitly matched")
  eq(matches[203].firstGroup, nil, "window with no tab group reports nil firstGroup")
  eq(matches[203].audible, false, "a window with no tab sounding is not audible")
  eq(bindings["prof-work"], "Alice (alice@work.example)", "profile binding learned")
end)

test("disambiguates identical titles across profiles and remembers bindings after distinct tabs close", function()
  local profiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 1, activeTabTitle = "PR #42", firstGroup = "dev" }),
      makeWindow({ id = 2, activeTabTitle = "New Tab", firstGroup = "ops" }),
    }),
    ["prof-personal"] = makeSnapshot("prof-personal", {
      makeWindow({ id = 3, activeTabTitle = "YouTube", firstGroup = nil }),
      makeWindow({ id = 4, activeTabTitle = "New Tab", firstGroup = "home" }),
    }),
  }
  local windows = {
    makeWindowdChrome({ id = 301, title = "PR #42 - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 302, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 303, title = "YouTube - Google Chrome - Alice (alice@personal.example)" }),
    makeWindowdChrome({ id = 304, title = "New Tab - Google Chrome - Alice (alice@personal.example)" }),
  }

  local matches, bindings = matchWindows(windows, profiles, {})
  eq(matches[302].firstGroup, "ops", "work New Tab gets ops")
  eq(matches[304].firstGroup, "home", "personal New Tab gets home")
  eq(bindings["prof-work"], "Alice (alice@work.example)", "work profile bound")
  eq(bindings["prof-personal"], "Alice (alice@personal.example)", "personal profile bound")

  -- Now close the distinguishing tabs, leaving only "New Tab" in each profile.
  local onlyNewTabsProfiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 2, activeTabTitle = "New Tab", firstGroup = "ops" }),
    }),
    ["prof-personal"] = makeSnapshot("prof-personal", {
      makeWindow({ id = 4, activeTabTitle = "New Tab", firstGroup = "home" }),
    }),
  }
  local onlyNewTabsWindows = {
    makeWindowdChrome({ id = 302, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 304, title = "New Tab - Google Chrome - Alice (alice@personal.example)" }),
  }
  local matches2 = matchWindows(onlyNewTabsWindows, onlyNewTabsProfiles, bindings)
  eq(matches2[302].firstGroup, "ops", "remembered binding keeps work New Tab on ops")
  eq(matches2[304].firstGroup, "home", "remembered binding keeps personal New Tab on home")
end)

test("partial install in one profile never leaks labels onto another profile", function()
  local profiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 1, activeTabTitle = "PR #42", firstGroup = "dev" }),
      makeWindow({ id = 2, activeTabTitle = "New Tab", firstGroup = "ops" }),
    }),
  }
  local windows = {
    makeWindowdChrome({ id = 401, title = "PR #42 - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 402, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 403, title = "New Tab - Google Chrome - Alice (alice@personal.example)" }),
  }

  local matches = matchWindows(windows, profiles, {})
  eq(matches[401].firstGroup, "dev", "work PR matched")
  eq(matches[402].firstGroup, "ops", "work New Tab matched")
  eq(matches[403], nil, "personal New Tab stays unmatched")
end)

test("audio state breaks same-title ties; conflicting same-profile ties refuse to guess", function()
  local profiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 1, activeTabTitle = "Meet", activeTabAudible = false, firstGroup = "standup" }),
      makeWindow({ id = 2, activeTabTitle = "Meet", activeTabAudible = true, firstGroup = "allhands" }),
      makeWindow({ id = 3, activeTabTitle = "New Tab", firstGroup = "alpha" }),
      makeWindow({ id = 4, activeTabTitle = "New Tab", firstGroup = "beta" }),
      makeWindow({ id = 5, activeTabTitle = "Scratch", anyTabAudible = true, firstGroup = "same" }),
      makeWindow({ id = 6, activeTabTitle = "Scratch", anyTabAudible = false, firstGroup = "same" }),
    }),
  }
  local windows = {
    makeWindowdChrome({ id = 501, title = "Meet - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 502, title = "Meet - Audio playing - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 503, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 504, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 505, title = "Scratch - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 506, title = "Scratch - Google Chrome - Alice (alice@work.example)" }),
  }

  local matches, _, notes = matchWindows(windows, profiles, {})
  eq(matches[501].firstGroup, "standup", "silent Meet matches non-audible window")
  eq(matches[502].firstGroup, "allhands", "Audio playing Meet matches audible window")
  eq(matches[503], nil, "conflicting New Tab tie left unmatched")
  eq(matches[504], nil, "conflicting New Tab tie left unmatched")
  eq(matches[505].firstGroup, "same", "agreeing tie resolves safely")
  eq(matches[506].firstGroup, "same", "agreeing tie resolves safely")
  eq(matches[505].audible, false, "disagreeing background audio on a tie is not guessed")
  eq(matches[506].audible, false, "disagreeing background audio on a tie is not guessed")
  assert(#notes >= 1, "ambiguity logged")
end)

test("a quiet window is told from an audible one of the same title; a recording one is not", function()
  local profiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 1, activeTabTitle = "Meet", activeTabAudible = true, firstGroup = "calls" }),
      makeWindow({ id = 2, activeTabTitle = "Meet", activeTabAudible = false, firstGroup = "docs" }),
    }),
  }
  local function matchOne(title)
    return matchWindows({ makeWindowdChrome({ id = 601, title = title }) }, profiles, {})[601]
  end
  eq(matchOne("Meet - Google Chrome - Alice").firstGroup, "docs", "the quiet window is the quiet tab's")
  eq(matchOne("Meet - Audio playing - Google Chrome - Alice").firstGroup, "calls", "the audible one the audible tab's")
  eq(matchOne("Meet - Camera recording - Google Chrome - Alice"), nil, "a recording title hides its sound: no guess")
end)

test("incognito windows match only incognito snapshots", function()
  local profiles = {
    ["prof-work"] = makeSnapshot("prof-work", {
      makeWindow({ id = 1, incognito = false, activeTabTitle = "New Tab", firstGroup = "work-group" }),
      makeWindow({ id = 2, incognito = true, activeTabTitle = "New Tab", firstGroup = "secret-group" }),
    }),
  }
  local windows = {
    makeWindowdChrome({ id = 601, title = "New Tab - Google Chrome - Alice (alice@work.example)" }),
    makeWindowdChrome({ id = 602, title = "New Tab - Google Chrome (Incognito)" }),
  }

  local matches = matchWindows(windows, profiles, {})
  eq(matches[601].firstGroup, "work-group", "regular matches regular")
  eq(matches[602].firstGroup, "secret-group", "incognito matches incognito")
end)

test("keeps the six newest profiles, dropping the oldest and its binding", function()
  local mod, world = loadFresh()
  for i = 1, 7 do
    local snap = makeSnapshot("prof-" .. i, {
      makeWindow({ id = i, activeTabTitle = "Page " .. i, firstGroup = "group-" .. i }),
    }, 1700000000000 + i)
    assert(mod.updateSnapshot(snap))
    if i == 1 then
      local info = mod.describe({ makeWindowdChrome({ id = 801, title = "Page 1 - Google Chrome - One" }) })
      eq(info[801].group, "group-1", "the first profile is matched while it is kept")
      eq(mod.status().bindings["prof-1"], "One", "and bound")
    end
  end
  eq(mod.status().profiles, 6, "six profiles kept")
  eq(mod.status().bindings["prof-1"], nil, "the oldest profile's binding went with it")
  local info = mod.describe({ makeWindowdChrome({ id = 801, title = "Page 1 - Google Chrome - One" }) })
  eq(info[801].group, nil, "the oldest profile's windows no longer match")
  assert(table.concat(world.logs, "\n"):find("dropped profile prof-1", 1, true), "the drop is logged")
end)

test("start configures loopback httpserver, restores saved state, and stops on shutdown", function()
  local prevStopped = false
  local savedSnap = makeSnapshot("prof-saved", {
    makeWindow({ id = 1, activeTabTitle = "Docs", firstGroup = "saved-group" }),
  }, 1700000000000)
  local olderSnap = makeSnapshot("prof-older", { makeWindow({ id = 1, activeTabTitle = "Mail" }) }, 1700000000000)
  olderSnap.version, olderSnap.windows[1].anyTabAudible = 1, nil
  local mod, world = loadFresh({
    now = 1700000005,
    prevShutdown = function()
      prevStopped = true
    end,
    settings = {
      ["chrome_tabs.state"] = {
        profiles = { ["prof-saved"] = savedSnap, ["prof-older"] = olderSnap },
        bindings = { ["prof-saved"] = "Alice (alice@work.example)", ["prof-older"] = "Bob" },
      },
    },
  })

  mod.start()
  eq(#world.servers, 1, "one httpserver created")
  local srv = world.servers[1]
  eq(srv.ssl, false, "ssl disabled")
  eq(srv.bonjour, false, "bonjour disabled")
  eq(srv.interface, "127.0.0.1", "bound to loopback")
  eq(srv.port, 47891, "configured port")
  eq(srv.started, true, "server started")
  eq(mod.status().profiles, 1, "a saved snapshot of an older version is dropped")
  eq(mod.status().bindings["prof-older"], "Bob", "its binding kept for the reloaded extension")
  assert(table.concat(world.logs, "\n"):find("dropped saved profile prof-old: snapshot version 1, not 2", 1, true))

  local info = mod.describe({
    makeWindowdChrome({ id = 701, title = "Docs - Google Chrome - Alice (alice@work.example)" }),
  })
  eq(info[701].group, "saved-group", "restored snapshot available immediately after reload")

  local body, code, resHeaders = srv.callback(
    "POST",
    "/snapshot",
    { origin = "chrome-extension://abcdefghijklmnop", ["Content-Type"] = "application/json" },
    "bad"
  )
  eq(code, 400, "httpserver callback returns status through real failure.guarded")
  eq(type(body), "string", "httpserver callback returns body string")
  eq(resHeaders["Content-Type"], "application/json", "httpserver callback returns headers table")

  -- Calling start() twice is idempotent.
  mod.start()
  eq(#world.servers, 1, "second start does not create another server")

  assert(mod.updateSnapshot(makeSnapshot("prof-late", { makeWindow({ activeTabTitle = "Late" }) }, 1700000004000)))
  eq(world.settingsWrites, nil, "nothing written before shutdown")
  _G.hs.shutdownCallback()
  eq(world.settingsWrites, 1, "shutdown writes the state once")
  assert(world.settings["chrome_tabs.state"].profiles["prof-late"], "with the snapshots that came since the load")
  eq(srv.stopped, true, "shutdown stops httpserver")
  eq(prevStopped, true, "previous shutdown callback chained")
end)

h.finish()
