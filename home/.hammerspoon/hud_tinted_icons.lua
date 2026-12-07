-- The HUD's unselected-row icons: macOS's Tinted rendering of each app icon,
-- which only scripts/macos/tinted_icons.swift can produce, fetched off the
-- open path. icon(bundle) answers from the cache and queues a miss; flush()
-- starts one helper run for the queue (one at a time) and hands what it
-- rendered to onReady as { [bundleId] = dataUrl }. A failed run alerts, and
-- its bundles are fetched again on the next open.
local M = {}

local SCRIPT = os.getenv("HOME") .. "/.dotfiles/scripts/macos/tinted_icons.swift"
local TIMEOUT = 20

function M.new(px, fail, guarded, log, onReady)
  local runTask = require("task_runner").new(fail, guarded)
  local rendered = {}
  local pending = {}
  local queued = {}
  local job = nil
  local flush

  local function run(batch)
    local args = { tostring(px) }
    for _, bundle in ipairs(batch) do
      table.insert(args, bundle)
    end
    local startedAt = hs.timer.secondsSinceEpoch()
    local function forget()
      for _, bundle in ipairs(batch) do
        pending[bundle] = nil
      end
      flush()
    end
    job = runTask({
      path = SCRIPT,
      args = args,
      label = "tinted_icons.swift",
      timeout = TIMEOUT,
      aborted = forget,
      done = function(code, out, err)
        local ok, decoded = code == 0, nil
        if ok then
          ok, decoded = pcall(hs.json.decode, out)
        end
        if not ok or type(decoded) ~= "table" then
          forget()
          fail(string.format("tinted_icons.swift exited %d with no icon map: %s%s", code, out, err))
        end
        local ready, loaded = {}, 0
        for _, bundle in ipairs(batch) do
          pending[bundle] = nil
          rendered[bundle] = decoded[bundle] or false
          if decoded[bundle] then
            ready[bundle] = decoded[bundle]
            loaded = loaded + 1
          end
        end
        log("tinted icons: loaded %d/%d in %.0f ms", loaded, #batch, (hs.timer.secondsSinceEpoch() - startedAt) * 1000)
        flush()
        if next(ready) then
          onReady(ready)
        end
      end,
    })
  end

  flush = function()
    if (job and job.running) or #queued == 0 then
      return
    end
    local batch = queued
    queued = {}
    run(batch)
  end

  local function icon(bundle)
    if rendered[bundle] == nil and not pending[bundle] then
      pending[bundle] = true
      table.insert(queued, bundle)
    end
    return rendered[bundle] or nil
  end

  return { icon = icon, flush = flush }
end

return M
