-- The HUD's app icons: macOS's light, dark, and per-appearance Tinted
-- renderings of each app icon, which scripts/macos/app_icons.swift produces
-- through IconServices off the open path. icon(variant, bundle) answers from
-- the cache and queues a bundle miss; where the helper has not answered or had
-- no icon, light and dark fall back to hs.image's, which follows AppKit's
-- cached appearance. flush() starts one helper run for the queue (one at a
-- time) and hands what it rendered to onReady as { [key(variant, bundle)] =
-- dataUrl }. A failed run alerts, and its bundles are fetched again on the
-- next open.
local M = {}

local SCRIPT = os.getenv("HOME") .. "/.dotfiles/scripts/macos/app_icons.swift"
local VARIANTS = { "light", "dark", "tinted-light", "tinted-dark" }
local FALLBACK_VARIANTS = { light = true, dark = true }
local TIMEOUT = 20

-- The page's icon key; app_icons.swift emits the same form.
function M.key(variant, bundle)
  return variant .. ":" .. bundle
end

function M.tintedVariant(appearance)
  return "tinted-" .. appearance
end

function M.new(px, fail, guarded, log, onReady)
  local runTask = require("task_runner").new(fail, guarded)
  local rendered = {}
  local fallbacks = {}
  local pending = {}
  local queued = {}
  local job = nil
  local flush

  local function fallback(bundle)
    local cached = fallbacks[bundle]
    if cached == nil then
      local img = hs.image.imageFromAppBundle(bundle)
      cached = img and img:setSize({ w = px, h = px }):encodeAsURLString(false, "PNG") or false
      fallbacks[bundle] = cached
    end
    return cached or nil
  end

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
      label = "app_icons.swift",
      timeout = TIMEOUT,
      aborted = forget,
      done = function(code, out, err)
        local ok, decoded = code == 0, nil
        if ok then
          ok, decoded = pcall(hs.json.decode, out)
        end
        if not ok or type(decoded) ~= "table" then
          forget()
          fail(string.format("app_icons.swift exited %d with no icon map: %s%s", code, out, err))
        end
        local ready, loaded = {}, 0
        for _, bundle in ipairs(batch) do
          pending[bundle] = nil
          local any = false
          for _, variant in ipairs(VARIANTS) do
            local key = M.key(variant, bundle)
            local url = decoded[key]
            rendered[key] = url or false
            if url then
              ready[key] = url
              any = true
            end
          end
          if any then
            loaded = loaded + 1
          end
        end
        log("app icons: loaded %d/%d in %.0f ms", loaded, #batch, (hs.timer.secondsSinceEpoch() - startedAt) * 1000)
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

  local function icon(variant, bundle)
    local url = rendered[M.key(variant, bundle)]
    if url == nil and not pending[bundle] then
      pending[bundle] = true
      table.insert(queued, bundle)
    end
    if not url and FALLBACK_VARIANTS[variant] then
      return fallback(bundle)
    end
    return url or nil
  end

  return { icon = icon, flush = flush }
end

return M
