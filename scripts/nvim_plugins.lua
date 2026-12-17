-- nvim_plugins.lua -- put this machine's nvim plugins at the commits in
-- nvim-pack-lock.json. nvim does not: at start it installs a plugin that is
-- missing and leaves one it has at whatever commit it is at, so a pulled
-- update, a security fix included, would never arrive. Run by dotup
-- (scripts/update.sh):
--
--   nvim -l scripts/nvim_plugins.lua
--
--   every plugin at its pin   one line; nothing is fetched
--   at another commit         fetched and checked out, in either direction
--   missing                   installed
--   on disk, not in the lock  error naming it, and nothing is changed
--
-- After a change nvim is started once, which builds the treesitter parsers
-- the new commits want (core/treesitter.lua) and shows that the config loads.
-- Exit 0 = every plugin is at its pin.

local function fail(message)
  io.stderr:write("error: nvim plugins: " .. message .. "\n")
  os.exit(1)
end

if vim.fn.has("nvim-0.13") == 0 then
  fail(("nvim is %s, the config needs 0.13 or later (nix/neovim.nix)"):format(tostring(vim.version())))
end

-- The default without vim.pack's progress lines, which end in no newline.
vim.o.messagesopt = "hit-enter,history:500,progress:"

local lock_path = vim.go.packlockfile
local plugin_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "site/pack/core/opt")

local lock_file, lock_err = io.open(lock_path, "rb")
if not lock_file then
  fail(lock_err .. "; scripts/setup_user_symlinks.sh links it")
end
local pins = vim.json.decode(lock_file:read("*a")).plugins
lock_file:close()

-- The commit a plugin is at, or nil where it is not installed.
local function commit(name)
  local path = vim.fs.joinpath(plugin_dir, name)
  if not vim.uv.fs_stat(path) then
    return nil
  end
  local git = vim.system({ "git", "-C", path, "rev-parse", "HEAD" }, { text = true }):wait()
  if git.code ~= 0 then
    fail(("%s is no git repository: %s"):format(path, vim.trim(git.stderr)))
  end
  return vim.trim(git.stdout)
end

local function commits()
  local at = {}
  for name in pairs(pins) do
    at[name] = commit(name)
  end
  return at
end

local function names_off_pin(at)
  local names = {}
  for name, pin in vim.spairs(pins) do
    if at[name] ~= pin.rev then
      names[#names + 1] = name
    end
  end
  return names
end

local function short(rev)
  return rev and "at " .. rev:sub(1, 8) or "not installed"
end

local unpinned = {}
for name in vim.fs.dir(plugin_dir) do
  if not pins[name] then
    unpinned[#unpinned + 1] = name
  end
end
if #unpinned > 0 then
  fail(
    ("in %s but not in the lockfile: %s. nvim would add them to it again; if a pull dropped them, delete those folders"):format(
      plugin_dir,
      table.concat(unpinned, ", ")
    )
  )
end

local before = commits()
local stale = names_off_pin(before)
if #stale == 0 then
  print(("already applied: %d plugins at their pins"):format(vim.tbl_count(pins)))
  os.exit(0)
end

-- vim.pack gets a copy: it rewrites the lockfile without a plugin it could not install.
local lock_copy = vim.fn.tempname()
assert(vim.uv.fs_copyfile(lock_path, lock_copy))
vim.go.packlockfile = lock_copy

-- The first call into vim.pack installs what is missing, here without asking.
local ok, err = pcall(function()
  vim.pack.add({}, { confirm = false })
  local installed = vim.tbl_filter(function(name)
    return before[name] ~= nil
  end, stale)
  vim.pack.update(installed, { force = true, target = "lockfile" })
end)

local after = commits()
for _, name in ipairs(stale) do
  if after[name] ~= before[name] then
    local line = ("%s: %s, now %s"):format(name, short(before[name]), short(after[name]))
    print(line)
    local note = vim.fs.joinpath(vim.fs.dirname(vim.fs.abspath(arg[0])), "event_log_note.sh")
    local logged = vim.system({ note, "nvim_plugins", line }, { text = true }):wait()
    if logged.code ~= 0 then
      fail(vim.trim(logged.stderr))
    end
  end
end

local problems = vim.tbl_map(function(name)
  return ("%s is %s, its pin is %s"):format(name, short(after[name]), pins[name].rev:sub(1, 8))
end, names_off_pin(after))
if not ok then
  problems[#problems + 1] = tostring(err)
end
if #problems > 0 then
  fail(("%s. No network? See %s/nvim-pack.log"):format(table.concat(problems, "; "), vim.fn.stdpath("log")))
end

print("starting nvim once; treesitter parsers are rebuilt now if they changed")
io.stdout:flush()
local check = { vim.v.progpath, "--headless", "-c", 'if v:errmsg != "" | cquit | endif', "-c", "qall!" }
local start = vim.system(check, { text = true, timeout = 900000 }):wait()
if start.code ~= 0 then
  fail(("nvim reports an error at start (exit %d):\n%s"):format(start.code, vim.trim(start.stderr .. start.stdout)))
end
print("nvim starts without errors; restart any that is open")
