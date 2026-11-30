-- Pure logic for ghostty_rshot.lua: clipboard UTI filtering, PNG header
-- parsing, ps/ssh/tmux inspection, upload command construction, and
-- AppleScript string escaping. Kept free of hs.* so it tests cleanly under
-- plain Lua in CI.
local M = {}

local IMAGE_UTIS = {
  ["public.png"] = true,
  ["public.tiff"] = true,
  ["public.jpeg"] = true,
  ["com.compuserve.gif"] = true,
  ["org.webmproject.webp"] = true,
  ["public.heic"] = true,
  ["public.heif"] = true,
}

-- True when the pasteboard holds an image and not a Finder file copy (Finder
-- puts public.file-url alongside a public.tiff file icon).
function M.hasImageUTI(utis)
  if type(utis) ~= "table" then
    return false
  end
  local hasImage = false
  for _, uti in ipairs(utis) do
    if uti == "public.file-url" then
      return false
    end
    if IMAGE_UTIS[uti] then
      hasImage = true
    end
  end
  return hasImage
end

local PNG_SIG = "\137PNG\r\n\26\n"

local function readUint32BE(s, offset)
  local b1, b2, b3, b4 = s:byte(offset, offset + 3)
  return ((b1 * 256 + b2) * 256 + b3) * 256 + b4
end

-- Pixel width and height from a PNG's IHDR chunk, or nil if not a PNG.
function M.pngDimensions(bytes)
  if type(bytes) ~= "string" or #bytes < 24 or bytes:sub(1, 8) ~= PNG_SIG then
    return nil
  end
  return readUint32BE(bytes, 17), readUint32BE(bytes, 21)
end

function M.formatBytes(n)
  if n < 1024 then
    return string.format("%d B", n)
  elseif n < 10 * 1024 then
    return string.format("%.1f KB", n / 1024)
  elseif n < 1024 * 1024 then
    return string.format("%.0f KB", n / 1024)
  end
  return string.format("%.1f MB", n / (1024 * 1024))
end

-- Strips /dev/ for `ps -t <tty>`. Returns nil for unexpected paths.
function M.shortTty(tty)
  if type(tty) ~= "string" then
    return nil
  end
  local short = tty:match("^/dev/([A-Za-z0-9._/-]+)$")
  return short
end

-- Parses `ps -ww -t <tty> -o pid=,ppid=,stat=,args=`.
function M.parsePsOutput(text)
  local procs = {}
  if type(text) ~= "string" then
    return procs
  end
  for line in text:gmatch("[^\r\n]+") do
    local pid, ppid, stat, args = line:match("^%s*(%d+)%s+(%d+)%s+(%S+)%s+(.-)%s*$")
    if pid then
      table.insert(procs, {
        pid = tonumber(pid),
        ppid = tonumber(ppid),
        stat = stat,
        foreground = stat:find("+", 1, true) ~= nil,
        args = args,
      })
    end
  end
  return procs
end

function M.splitWords(str)
  local words = {}
  if type(str) ~= "string" then
    return words
  end
  for word in str:gmatch("%S+") do
    table.insert(words, word)
  end
  return words
end

local function basename(path)
  return type(path) == "string" and (path:match("([^/]+)$") or path) or ""
end

-- OpenSSH ssh(1) option classification.
local SSH_NO_ARG = {}
for c in ("46AaCfGgKkMNnqsTtVvXxYy"):gmatch(".") do
  SSH_NO_ARG[c] = true
end

local SSH_TAKES_ARG = {}
for c in ("BbcDEeFIiJLlmOopQRSWw"):gmatch(".") do
  SSH_TAKES_ARG[c] = true
end

-- Flags that mark non-interactive ssh invocations: ProxyJump stdio forwarder
-- (-W), port-forward-only (-N), control commands (-O), config/version dump.
local SSH_DISQUALIFY = { W = true, N = true, O = true, G = true, V = true }

-- Connection-identity flags carried over to the upload ssh call.
local SSH_KEEP_NO_ARG = { ["4"] = true, ["6"] = true }
local SSH_KEEP_WITH_ARG = { F = true, i = true, J = true, l = true, p = true }

-- Allowlisted -o keys so connection settings (ProxyCommand, Port, ...) carry
-- over without pulling in RemoteCommand, RequestTTY, or port forwards.
local SAFE_SSH_OPTIONS = {
  addressfamily = true,
  bindaddress = true,
  bindinterface = true,
  canonicaldomains = true,
  canonicalizehostname = true,
  certificatefile = true,
  ciphers = true,
  connecttimeout = true,
  controlpath = true,
  gssapiauthentication = true,
  hostkeyalgorithms = true,
  hostname = true,
  identitiesonly = true,
  identityfile = true,
  kexalgorithms = true,
  macs = true,
  port = true,
  preferredauthentications = true,
  proxycommand = true,
  proxyjump = true,
  pubkeyauthentication = true,
  serveralivecountmax = true,
  serveraliveinterval = true,
  stricthostkeychecking = true,
  user = true,
  userknownhostsfile = true,
}

local function isSafeSshOption(val)
  local key = type(val) == "string" and val:match("^%s*([A-Za-z0-9]+)")
  return key ~= nil and SAFE_SSH_OPTIONS[key:lower()] == true
end

-- Parses an ssh argv list into { destination, displayHost, sshArgs }, or nil
-- if it is not an interactive remote ssh command.
function M.parseSshArgs(argv)
  if type(argv) ~= "table" or basename(argv[1]) ~= "ssh" then
    return nil
  end
  local sshArgs = {}
  local loginUser = nil
  local destination = nil
  local i = 2
  while i <= #argv do
    local tok = argv[i]
    if tok == "--" then
      destination = argv[i + 1]
      break
    elseif tok:sub(1, 1) == "-" and #tok > 1 then
      local j = 2
      while j <= #tok do
        local ch = tok:sub(j, j)
        if SSH_DISQUALIFY[ch] then
          return nil
        elseif SSH_TAKES_ARG[ch] then
          local val
          if j < #tok then
            val = tok:sub(j + 1)
          else
            i = i + 1
            val = argv[i]
          end
          if not val then
            return nil
          end
          if ch == "l" then
            loginUser = val
          end
          if SSH_KEEP_WITH_ARG[ch] then
            table.insert(sshArgs, "-" .. ch)
            table.insert(sshArgs, val)
          elseif ch == "o" and isSafeSshOption(val) then
            table.insert(sshArgs, "-o")
            table.insert(sshArgs, val)
          end
          break
        elseif SSH_NO_ARG[ch] then
          if SSH_KEEP_NO_ARG[ch] then
            table.insert(sshArgs, "-" .. ch)
          end
          j = j + 1
        else
          -- Unknown option: stop treating this argv as a plain ssh target.
          return nil
        end
      end
    else
      destination = tok
      break
    end
    i = i + 1
  end

  if not destination or destination == "" then
    return nil
  end

  local displayHost = destination:gsub("^ssh://", "")
  if loginUser and not displayHost:find("@", 1, true) then
    displayHost = loginUser .. "@" .. displayHost
  end

  return {
    destination = destination,
    displayHost = displayHost,
    sshArgs = sshArgs,
  }
end

-- Picks the primary foreground ssh process on a tty (ignoring ProxyJump's -W
-- child and preferring an ssh whose parent is not itself another ssh).
function M.findForegroundSsh(procs)
  local candidates = {}
  local sshPids = {}
  for _, p in ipairs(procs) do
    if p.foreground then
      local target = M.parseSshArgs(M.splitWords(p.args))
      if target then
        sshPids[p.pid] = true
        table.insert(candidates, { proc = p, target = target })
      end
    end
  end
  if #candidates == 0 then
    return nil
  end
  for _, c in ipairs(candidates) do
    if not sshPids[c.proc.ppid] then
      return c.target
    end
  end
  return candidates[1].target
end

local TMUX_NO_ARG = {}
for c in ("2CDlNuUvV"):gmatch(".") do
  TMUX_NO_ARG[c] = true
end

local TMUX_TAKES_ARG = { c = true, f = true, L = true, S = true, T = true }

-- Extracts socket flags (-L / -S) from a foreground tmux client, or nil if no
-- tmux client is in the foreground.
function M.findForegroundTmux(procs)
  for _, p in ipairs(procs) do
    if p.foreground then
      local argv = M.splitWords(p.args)
      if basename(argv[1]) == "tmux" then
        local socketArgs = {}
        local i = 2
        while i <= #argv do
          local tok = argv[i]
          if tok == "--" or tok:sub(1, 1) ~= "-" or #tok == 1 then
            break
          end
          local j = 2
          while j <= #tok do
            local ch = tok:sub(j, j)
            if TMUX_TAKES_ARG[ch] then
              local val
              if j < #tok then
                val = tok:sub(j + 1)
              else
                i = i + 1
                val = argv[i]
              end
              if (ch == "L" or ch == "S") and val then
                table.insert(socketArgs, "-" .. ch)
                table.insert(socketArgs, val)
              end
              break
            elseif TMUX_NO_ARG[ch] then
              j = j + 1
            else
              break
            end
          end
          i = i + 1
        end
        return { socketArgs = socketArgs }
      end
    end
  end
  return nil
end

-- Parses `tmux list-clients -F "#{client_tty}\t#{pane_tty}"` and returns the
-- active pane's tty for `clientTty`.
function M.parseTmuxClients(output, clientTty)
  if type(output) ~= "string" or type(clientTty) ~= "string" then
    return nil
  end
  for line in output:gmatch("[^\r\n]+") do
    local ctty, ptty = line:match("^([^\t]+)\t([^\t]+)$")
    if ctty == clientTty then
      return ptty
    end
  end
  return nil
end

-- Builds the argv for `/usr/bin/ssh` to upload stdin as ~/screenshots/<filename>
-- and prune PNGs older than 7 days, matching home/.config/fish/functions/rshot.fish.
function M.buildUploadSshArgs(target, filename)
  assert(
    type(filename) == "string" and filename:match("^[0-9]+_[0-9]+%.png$"),
    "invalid screenshot filename: " .. tostring(filename)
  )
  local args = {
    "-T",
    "-o",
    "BatchMode=yes",
    "-o",
    "ClearAllForwardings=yes",
    "-o",
    "RequestTTY=no",
    "-o",
    "RemoteCommand=none",
  }
  for _, a in ipairs(target.sshArgs or {}) do
    table.insert(args, a)
  end
  table.insert(args, "--")
  table.insert(args, target.destination)
  table.insert(
    args,
    string.format(
      'mkdir -p ~/screenshots && f=$HOME/screenshots/%s && cat > "$f" && find ~/screenshots -name \'*.png\' -mtime +7 -delete && echo "$f"',
      filename
    )
  )
  return args
end

-- Extracts the absolute remote PNG path from ssh stdout, or nil if unexpected.
function M.parseRemotePath(stdout)
  if type(stdout) ~= "string" then
    return nil
  end
  local last = nil
  for line in stdout:gmatch("[^\r\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed ~= "" then
      last = trimmed
    end
  end
  if not last then
    return nil
  end
  if last:sub(1, 1) ~= "/" or not last:match("%.png$") or last:find("%c") then
    return nil
  end
  return last
end

function M.escapeAppleScriptString(s)
  assert(type(s) == "string" and not s:find("[\r\n]"), "AppleScript string must be a single line")
  return (s:gsub("\\", "\\\\"):gsub('"', '\\"'))
end

return M
