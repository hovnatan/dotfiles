-- Shared Rex facts: its bundle id, its CLI and what that writes, and the
-- grammar of its window titles.
local M = {}

M.BUNDLE_ID = "com.superlogical.rex"

-- The rex command, nil where the app is not installed. Hammerspoon's PATH
-- lacks Homebrew's bin, which links to this.
function M.cli()
  local app = hs.application.pathForBundleID(M.BUNDLE_ID)
  return app and app .. "/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
end

-- Its arguments: no server is started, as Hammerspoon's child, and one asked
-- has 5 seconds to answer.
function M.args(...)
  return { "--autostart=false", "--timeout", "5s", ... }
end

-- The list under `key` in what `label`, a command with --json, wrote; nil and
-- why where there is none.
function M.listIn(label, out, key)
  local ok, decoded = pcall(hs.json.decode, out)
  if not ok or type(decoded) ~= "table" or type(decoded[key]) ~= "table" then
    return nil, string.format("%s wrote no %s: %s", label, key, out:sub(1, 120))
  end
  return decoded[key]
end

-- The hosts in what `rex hosts --json` wrote, each { label =, endpoints = };
-- nil and why where it is no such list.
function M.hostsIn(out)
  local entries, why = M.listIn("rex hosts", out, "hosts")
  if not entries then
    return nil, why
  end
  local hosts = {}
  for _, entry in ipairs(entries) do
    local host = entry.host
    if type(host) ~= "table" or type(host.label) ~= "string" or type(host.endpoints) ~= "table" then
      return nil, "rex hosts lists a host with no label or endpoints: " .. hs.inspect(entry)
    end
    table.insert(hosts, host)
  end
  return hosts
end

-- The label of the session a window shows, nil for a window that shows none.
-- Rex (1.0.0) titles a session's window "<focused tab's title> - <session
-- label>" and has no setting for it, so a label holding " - " comes back as
-- its last part, and a tab titled "Settings" hides its session:
--   "Review PR - dotfiles"                -> "dotfiles"
--   "fish: ~/work - a.b - dotfiles" -> "dotfiles"
--   "Settings - Panes"                    -> nil (the app's settings window)
--   "Rex Diagnostics"                     -> nil
function M.sessionOfTitle(title)
  local tab, session = title:match("^(.*) %- (.+)$")
  if not session or tab == "Settings" or not session:match("%S") then
    return nil
  end
  return session
end

return M
