-- Shared Chrome mechanism. Policy stays with the callers (app_hotkeys raises
-- an existing profile window, url_dispatcher hands a URL to one); this owns
-- the argv contract and the app lookup so a change to either lands in one
-- place.
local toast = require("toast")

local M = {}

M.BUNDLE_ID = "com.google.Chrome"

-- Not hs.application.get(): its miss path falls back to scanning every
-- running app's name and then every window's AX title, blocking Hammerspoon
-- precisely when Chrome is closed and the user is waiting for it.
function M.get()
  return hs.application.applicationsForBundleID(M.BUNDLE_ID)[1]
end

-- Hand Chrome a command line: start it, or reach the running one.
--   M.open({ profile = "Profile 1" })
--   M.open({ profile = "Profile 1", url = "https://x", raise = true })
--     -> open -nb com.google.Chrome --args --profile-directory=Profile 1 https://x
--
--   profile  profile directory to open in; absent, Chrome picks the one it
--            used last
--   url      page to open, as a tab in the profile's last window; absent,
--            that window comes forward
--   raise    activate Chrome once it has the command line
--
-- `open -n` reaches a running Chrome through a short-lived second instance,
-- which is what makes Chrome's switches work on an already-open browser.
-- macOS then activates that instance rather than Chrome, so `raise`
-- re-activates Chrome once the handoff is done (by then Chrome has already
-- brought the right window to the front of its own window stack).
-- Active open(1) tasks, kept rooted until they exit.
local running = {}

function M.open(opts)
  local args = { "-nb", M.BUNDLE_ID, "--args" }
  if opts.profile then
    args[#args + 1] = "--profile-directory=" .. opts.profile
  end
  if opts.url then
    args[#args + 1] = opts.url
  end

  local task
  local function onDone(code, stdout, stderr)
    running[task] = nil
    if code ~= 0 then
      local detail = ((stderr or "") .. (stdout or "")):match("^%s*(.-)%s*$")
      toast.show(string.format("chrome: open failed (exit %s): %s", tostring(code), detail), {
        tone = "red",
        seconds = 4,
      })
      return
    end
    if opts.raise then
      M.raiseTimer = hs.timer.doAfter(0.2, function()
        local app = M.get()
        if app then
          app:activate()
        end
      end)
    end
  end

  -- An empty environment for open(1), as scripts/macos/open_clean.sh gives
  -- it (history there): `open` hands its own environment to an app it
  -- starts, so a Chrome started here would otherwise carry Hammerspoon's,
  -- which is a shell's whenever Hammerspoon was relaunched from one. With
  -- none passed, launchd fills in what a Dock launch gets. Done in place
  -- rather than through the script, which costs a bash start and a log
  -- directory on every clicked link.
  task = assert(hs.task.new("/usr/bin/open", onDone, args), "chrome.open: could not create open task")
  assert(task:setEnvironment({}), "chrome.open: could not clear open's environment")
  running[task] = true
  if not task:start() then
    running[task] = nil
    error("chrome.open: could not start /usr/bin/open")
  end
end

-- Chrome's Profiles menu and window titles decorate profile names as either
-- "Name" directly or "Person (name)" (when multiple profiles share a display
-- name).
function M.profileMatchesTitle(title, name)
  if title == name then
    return true
  end
  local suffix = " (" .. name .. ")"
  return #title > #suffix and title:sub(-#suffix) == suffix
end

-- The name inside a decorated title ("Person (name)" -> "name"), else the
-- title itself.
function M.profileShortName(title)
  return title:match("^.- %((.+)%)$") or title
end

local LOCAL_STATE = os.getenv("HOME") .. "/Library/Application Support/Google/Chrome/Local State"
local profiles = { stamp = nil, names = {} }

-- The name Chrome shows for the profile directory `profileDir` ("Profile 1"
-- -> "Work"), nil when it has none. Local State is decoded again only once
-- Chrome has rewritten it (it replaces the file, as a profile rename does):
-- the decode takes 10 to 20 ms (2026-12-01), which every HUD opening would
-- otherwise pay. No file (Chrome never run here), no names.
function M.profileName(profileDir)
  local file = hs.fs.attributes(LOCAL_STATE)
  local stamp = file and string.format("%s:%s:%s", file.ino, file.modification, file.size)
  if stamp ~= profiles.stamp then
    local state = file and hs.json.read(LOCAL_STATE)
    local names = {}
    for dir, info in pairs(state and state.profile and state.profile.info_cache or {}) do
      names[dir] = info.name
    end
    profiles = { stamp = stamp, names = names }
  end
  return profiles.names[profileDir]
end

-- Chrome's accessible title names the tab group of the tab in front, between
-- the page's title and what it says of the tab's state:
--   "Meet - Part of group gsuite - Audio playing" -> "Meet - Audio playing", "gsuite"
--   "Meet"                                        -> "Meet", nil
-- The last such marker is Chrome's: one in the page's own title comes before it.
local function splitTabGroup(tab)
  local before, after = tab:match("^(.*) %- Part of group (.*)$")
  if not before then
    return tab, nil
  end
  local cut = after:find(" - ", 1, true) or #after + 1
  return before .. after:sub(cut), after:sub(1, cut - 1)
end

local function splitProfile(title)
  local tab, profile = title:match("^(.*) %- Google Chrome %- (.-)$")
  if tab then
    return tab, profile ~= "" and profile or nil
  end
  tab = title:match("^(.*) %- Google Chrome %(Incognito%)$")
  if tab then
    return tab, "Incognito"
  end
  return title:match("^(.*) %- Google Chrome$"), nil
end

-- Split a Chrome window title into its tab title, raw profile suffix and tab
-- group:
--   "Docs - Google Chrome - Alice (a@work.io)" -> "Docs", "Alice (a@work.io)", nil
--   "New Tab - Google Chrome (Incognito)"      -> "New Tab", "Incognito", nil
--   "New Tab - Google Chrome"                  -> "New Tab", nil, nil
--   "Docs - Part of group ops - Google Chrome" -> "Docs", nil, "ops"
function M.parseWindowTitle(title)
  local tab, profile = splitProfile(title)
  if not tab then
    return title, nil, nil
  end
  local group
  tab, group = splitTabGroup(tab)
  return tab, profile, group
end

return M
