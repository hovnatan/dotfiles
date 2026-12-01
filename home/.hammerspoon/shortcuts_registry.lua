-- Registry of Hammerspoon keyboard shortcuts and mouse/Dock triggers.
-- Pure Lua at require time (no hs.* calls until bind/list run), so modules
-- that register triggers stay safe to load under unit-test doubles.
--
--   shortcuts.bind({ "alt" }, "0", { group = "Global", desc = "..." }, fn)
--   shortcuts.register({ group = "Ghostty", keys = "⌃V", desc = "..." })
--   shortcuts.list() -> { { name = "Apps", items = { { keys, desc }, ... } }, ... }
--   shortcuts.keysFor("eye_break_due") -> "⌥9", for an entry given that `id`
--
-- Groups list in the order they were first registered (init.lua's require
-- order), live hotkeys nobody registered last, under "Other".
local M = {}

local MOD_ORDER = { "ctrl", "alt", "shift", "cmd" }
local MOD_ALIAS = {
  ctrl = "ctrl",
  control = "ctrl",
  ["⌃"] = "ctrl",
  alt = "alt",
  opt = "alt",
  option = "alt",
  ["⌥"] = "alt",
  shift = "shift",
  ["⇧"] = "shift",
  cmd = "cmd",
  command = "cmd",
  ["⌘"] = "cmd",
}
local MOD_GLYPH = {
  ctrl = "⌃",
  alt = "⌥",
  shift = "⇧",
  cmd = "⌘",
}

local KEY_LABEL = {
  escape = "Esc",
  ["return"] = "↩",
  tab = "⇥",
  space = "Space",
  delete = "⌫",
  forwarddelete = "⌦",
  up = "↑",
  down = "↓",
  left = "←",
  right = "→",
}

local entries = {}
local byId = {}

local function requireNonEmpty(val, field, caller)
  if type(val) ~= "string" or val == "" then
    error(string.format("shortcuts_registry.%s: %s must be a non-empty string", caller, field))
  end
  return val
end

function M.formatCombo(mods, key)
  if type(mods) ~= "table" then
    error("shortcuts_registry.formatCombo: mods must be a table")
  end
  requireNonEmpty(key, "key", "formatCombo")

  local present = {}
  for _, m in ipairs(mods) do
    local canon = type(m) == "string" and MOD_ALIAS[m:lower()]
    if not canon then
      error("shortcuts_registry.formatCombo: unknown modifier " .. tostring(m))
    end
    present[canon] = true
  end

  local out = {}
  for _, canon in ipairs(MOD_ORDER) do
    if present[canon] then
      table.insert(out, MOD_GLYPH[canon])
    end
  end

  local lower = key:lower()
  local label = KEY_LABEL[lower]
  if not label then
    if #key == 1 then
      label = key:upper()
    elseif lower:match("^f%d+$") then
      label = lower:upper()
    else
      label = key
    end
  end
  table.insert(out, label)
  return table.concat(out)
end

local function store(record, id)
  if id ~= nil then
    requireNonEmpty(id, "id", "store")
    if byId[id] then
      error("shortcuts_registry: id " .. id .. " is registered twice")
    end
    byId[id] = record
  end
  table.insert(entries, record)
end

-- The keys of the entry registered with `id`.
function M.keysFor(id)
  local record = byId[id]
  if not record then
    error("shortcuts_registry.keysFor: nothing registered as " .. tostring(id))
  end
  return record.keys
end

function M.register(entry)
  if type(entry) ~= "table" then
    error("shortcuts_registry.register: entry must be a table")
  end
  store({
    group = requireNonEmpty(entry.group, "group", "register"),
    keys = requireNonEmpty(entry.keys, "keys", "register"),
    desc = requireNonEmpty(entry.desc, "desc", "register"),
  }, entry.id)
end

-- Binds through hs.hotkey.bind without a message argument (passing one would
-- make Hammerspoon pop an hs.alert toast on every press) and records the
-- binding only if hs.hotkey.bind succeeded.
function M.bind(mods, key, info, pressedFn, releasedFn, repeatFn)
  if type(info) ~= "table" then
    error("shortcuts_registry.bind: info must be a table")
  end
  local group = requireNonEmpty(info.group, "group", "bind")
  local desc = requireNonEmpty(info.desc, "desc", "bind")
  local keys = M.formatCombo(mods, key)

  local hk = hs.hotkey.bind(mods, key, pressedFn, releasedFn, repeatFn)
  if not hk then
    return nil
  end
  store({
    group = group,
    keys = keys,
    desc = desc,
    hotkey = hk,
  }, info.id)
  return hk
end

-- hs.hotkey's msg is "<idx>: <message>", or the bare idx with no message.
local function hotkeyDesc(hk)
  local prefix = hk.idx .. ": "
  if hk.msg:sub(1, #prefix) == prefix then
    return hk.msg:sub(#prefix + 1)
  end
  return "(unlabeled hotkey)"
end

-- Ordered groups of { name, items = { { keys, desc }, ... } }. Any live
-- hs.hotkey not bound through bind() appears under "Other", so nothing
-- active is hidden. `liveHotkeys` defaults to hs.hotkey.getHotkeys(), which
-- returns the very hotkey objects bind() stored.
function M.list(liveHotkeys)
  local result = {}
  local byName = {}
  local function addItem(groupName, item)
    local group = byName[groupName]
    if not group then
      group = { name = groupName, items = {} }
      byName[groupName] = group
      table.insert(result, group)
    end
    table.insert(group.items, item)
  end

  local bound = {}
  for _, entry in ipairs(entries) do
    addItem(entry.group, { keys = entry.keys, desc = entry.desc })
    if entry.hotkey then
      bound[entry.hotkey] = true
    end
  end

  local other = {}
  for _, hk in ipairs(liveHotkeys or hs.hotkey.getHotkeys()) do
    if not bound[hk] then
      table.insert(other, { keys = hk.idx, desc = hotkeyDesc(hk) })
    end
  end
  if #other > 0 then
    table.insert(result, { name = "Other", items = other })
  end
  return result
end

function M.reset()
  entries = {}
  byId = {}
end

return M
