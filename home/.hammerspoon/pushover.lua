-- Phone notifications through Pushover, for the Hammerspoon modules.
--
--   require("pushover").push("Eye break over", "The 10m break has ended.", function(sent, detail) ... end)
--     -> POST https://api.pushover.net/1/messages.json; then done(true, "sent"),
--        or done(false, <why not>) for the caller to log
--
-- Credentials are shared with home/.claude/mods/session-done/, kept outside
-- this public repo in ~/.dotfiles-private/home/.config/pushover/ (linked into
-- ~/.config/pushover by scripts/setup_user_symlinks.sh):
--   ~/.config/pushover/user   Pushover user key
--   ~/.config/pushover/token  Pushover application API token
-- Neither value is ever passed to `done`, which callers log.
local M = {}

local DIR = os.getenv("HOME") .. "/.config/pushover"
local USER_FILE = DIR .. "/user"
local TOKEN_FILE = DIR .. "/token"
local URL = "https://api.pushover.net/1/messages.json"

local function readSecret(path)
  local file = io.open(path)
  if not file then
    return nil
  end
  local line = file:read("l")
  file:close()
  local value = line and line:match("^%s*(.-)%s*$") or ""
  if value == "" then
    error("pushover: " .. path .. " is empty; put the key in it, or remove " .. DIR)
  end
  return value
end

-- Both credentials, or nil on a machine with neither file: the private repo is
-- optional, so a machine without Pushover configured is not at fault. One file
-- without the other, or an empty file, is.
local function credentials()
  local user = readSecret(USER_FILE)
  local token = readSecret(TOKEN_FILE)
  if not user and not token then
    return nil
  end
  if not user then
    error("pushover: " .. USER_FILE .. " is missing (while " .. TOKEN_FILE .. " exists)")
  end
  if not token then
    error("pushover: " .. TOKEN_FILE .. " is missing (while " .. USER_FILE .. " exists)")
  end
  return { user = user, token = token }
end

local function redact(text, creds)
  local out = tostring(text)
  local function escapePattern(s)
    return s:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%1")
  end
  out = out:gsub(escapePattern(creds.token), "<token>")
  out = out:gsub(escapePattern(creds.user), "<user>")
  return out
end

-- Send `message` under `title`. Returns at once; done(sent, detail) is
-- called when Pushover has answered, or straight away with no config.
function M.push(title, message, done)
  local creds = credentials()
  if not creds then
    done(false, "no pushover config (" .. DIR .. "): notifications are not set up on this machine")
    return
  end
  local payload = hs.json.encode({
    token = creds.token,
    user = creds.user,
    title = title,
    message = message,
  })
  hs.http.asyncPost(URL, payload, { ["Content-Type"] = "application/json" }, function(status, body)
    local ok, decoded = false, nil
    if type(body) == "string" and body ~= "" then
      ok, decoded = pcall(hs.json.decode, body)
    end
    if status == 200 and ok and type(decoded) == "table" and decoded.status == 1 then
      done(true, "sent")
    else
      done(false, string.format("Pushover answered %s: %s", tostring(status), redact(body, creds)))
    end
  end)
end

return M
