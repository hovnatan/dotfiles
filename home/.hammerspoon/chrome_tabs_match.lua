-- Which extension window (chrome_tabs.lua's snapshots) is which macOS Chrome
-- window (windowd's). Kept free of hs.*, so it runs under plain Lua.
--
-- Chrome's extension API exposes its own window ids, not macOS CGWindowIDs, and
-- does not expose profile names. Matching therefore binds each extension
-- profileKey to a macOS profile suffix 1-to-1 using all windows in that profile,
-- prefers the bindings it is handed, and of windows that tie says only what
-- holds for each of them.
--
-- A title says which window is which only while it is there (Chrome gives a
-- window an empty one at times, for minutes on end: seen 2026-12-16, in full
-- screen, cause unknown), is no other window's too, and is the snapshot's still.
-- So what a title has settled is kept as a link, by the two window ids, and
-- titles are matched only among the windows no link holds for:
--
--   "101" -> { window = 1665400825, profile = "Alice (alice@work.example)" }
--   windowd's id        the extension's, and the profile its title named
--
-- Chrome numbers its windows from one counter for all profiles, which goes on
-- over its restarts (components/sessions/core/session_id_generator.cc), so an
-- id never comes to mean another window.
local chrome = require("chrome")

local M = {}

-- The extension's window `ew` with the `title` Chrome shows for it: the name it
-- was given, else its tab's.
local function withTitle(ew, names)
  local titled = { title = names[ew.id] or ew.activeTabTitle }
  for field, value in pairs(ew) do
    titled[field] = value
  end
  return titled
end

local function windowScore(parsed, ew)
  if ew.incognito ~= parsed.isIncognito then
    return nil
  end
  local score
  if parsed.title == ew.title then
    score = 100
  elseif ew.title ~= "" and parsed.title:sub(1, #ew.title + 3) == ew.title .. " - " then
    -- The tab states chrome.parseWindowTitle leaves on the title (" - Pinned",
    -- " - Audio muted").
    score = 50
  else
    return nil
  end

  if parsed.isMinimized == ew.minimized then
    score = score + 20
  end
  -- A recording alert takes the place of "Audio playing" in the title, so a
  -- recording window's title does not say whether it sounds.
  local recording = parsed.media == "camera" or parsed.media == "mic"
  if not recording and (parsed.media == "audio") == ew.activeTabAudible then
    score = score + 15
  end
  if parsed.isFullscreen == ew.fullscreen then
    score = score + 10
  end
  if parsed.isCurrent and ew.focused then
    score = score + 5
  end
  return score
end

-- The links titles leave no doubt of: in each, either window is the only one the
-- other could be, whatever their scores.
local function certainLinks(sides)
  local links = {}
  for _, side in ipairs(sides) do
    -- The one window each could be; false once there are two.
    local candidate, claimant = {}, {}
    for _, p in ipairs(side.windows) do
      for _, ew in ipairs(side.reported) do
        if windowScore(p, ew) then
          candidate[p] = candidate[p] == nil and ew
          claimant[ew] = claimant[ew] == nil and p
        end
      end
    end
    for p, ew in pairs(candidate) do
      if ew and claimant[ew] then
        links[tostring(p.id)] = { window = ew.id, profile = p.profile }
      end
    end
  end
  return links
end

-- Those of `windows` whose id is not in `taken`.
local function without(windows, taken)
  local left = {}
  for _, w in ipairs(windows) do
    if not taken[w.id] then
      table.insert(left, w)
    end
  end
  return left
end

-- Best score first. Windows that tie are matched where there is a reported one
-- for each, as audible only when every one they tie for is.
-- Returns the matches by window id, how many and their score, and what to log.
local function matchBucket(windows, reported)
  local matched, matchedCount, totalScore, notes = {}, 0, 0, {}
  while true do
    local best, bestW, bestE
    for _, p in ipairs(windows) do
      for _, ew in ipairs(reported) do
        local score = windowScore(p, ew)
        if score and (not best or score > best) then
          best, bestW, bestE = score, p, ew
        end
      end
    end
    if not best then
      return matched, matchedCount, totalScore, notes
    end

    -- The windows that tie at `best`, and the reported ones they tie for.
    local tiedW, tiedE, allAudible = {}, {}, true
    for _, p in ipairs(windows) do
      if windowScore(p, bestE) == best then
        table.insert(tiedW, p)
      end
    end
    for _, ew in ipairs(reported) do
      if windowScore(bestW, ew) == best then
        table.insert(tiedE, ew)
        allAudible = allAudible and ew.anyTabAudible
      end
    end

    local takenW, takenE = {}, {}
    for i, p in ipairs(tiedW) do
      takenW[p.id] = true
      if tiedE[i] then
        takenE[tiedE[i].id] = true
      end
      if #tiedW <= #tiedE then
        matched[p.id] = { audible = allAudible }
        matchedCount, totalScore = matchedCount + 1, totalScore + best
      end
    end
    if #tiedW > #tiedE then
      table.insert(
        notes,
        string.format(
          "ambiguous match for %d Chrome window(s) titled %q against %d extension window(s)",
          #tiedW,
          bestW.title,
          #tiedE
        )
      )
    end
    windows, reported = without(windows, takenW), without(reported, takenE)
  end
end

-- Which bucket (macOS profile suffix) each profileKey's windows are matched
-- against, and which of those pairings to remember as bindings. Every pairing
-- is tried: chrome_tabs.lua keeps the profiles few. A bound one is tried even
-- where no title matches: titles that are all ties may be none once the linked
-- windows are set aside.
local function assignProfiles(profileKeys, bucketKeys, pairMetrics, bindings)
  local best = { count = -1, score = -1, solutions = {} }
  local usedBucket = {}
  local current = {}

  local function search(idx, countSum, scoreSum, boundSum)
    if idx > #profileKeys then
      if countSum > best.count or (countSum == best.count and scoreSum > best.score) then
        best = { count = countSum, score = scoreSum, solutions = {} }
      end
      if countSum == best.count and scoreSum == best.score then
        local solution = { bound = boundSum, buckets = {} }
        for pk, bk in pairs(current) do
          solution.buckets[pk] = bk
        end
        table.insert(best.solutions, solution)
      end
      return
    end

    local pk = profileKeys[idx]
    for _, bk in ipairs(bucketKeys) do
      local m = pairMetrics[pk][bk]
      if not usedBucket[bk] and (m.count > 0 or bindings[pk] == bk) then
        usedBucket[bk] = true
        current[pk] = bk
        search(idx + 1, countSum + m.count, scoreSum + m.score, boundSum + (bindings[pk] == bk and 1 or 0))
        current[pk] = nil
        usedBucket[bk] = nil
      end
    end
    search(idx + 1, countSum, scoreSum, boundSum)
  end

  search(1, 0, 0, 0)

  local function agreedAssignments(solutions)
    local out = {}
    for _, pk in ipairs(profileKeys) do
      local first = solutions[1].buckets[pk]
      if first ~= nil then
        local same = true
        for s = 2, #solutions do
          if solutions[s].buckets[pk] ~= first then
            same = false
            break
          end
        end
        if same then
          out[pk] = first
        end
      end
    end
    return out
  end

  local maxBound, mostBound = -1, {}
  for _, solution in ipairs(best.solutions) do
    if solution.bound > maxBound then
      maxBound, mostBound = solution.bound, {}
    end
    if solution.bound == maxBound then
      table.insert(mostBound, solution)
    end
  end

  -- Keep only assignments shared by every optimal solution so tied profiles
  -- never take each other's windows; learn only bindings unambiguous without
  -- relying on remembered history.
  return agreedAssignments(mostBound), agreedAssignments(best.solutions)
end

-- All links that hold now, and the set of reported windows they take: `certain`,
-- and of the old `links` those it does not contradict, of windows both sides
-- still have. `partial` is set while windowd's list may lack some.
local function relink(links, certain, parsed, reportedById, partial)
  local linked, listed = {}, {}
  for _, link in pairs(certain) do
    linked[link.window] = true
  end
  for _, p in ipairs(parsed) do
    listed[tostring(p.id)] = true
  end
  for key, link in pairs(links) do
    if not certain[key] and not linked[link.window] and reportedById[link.window] and (listed[key] or partial) then
      certain[key], linked[link.window] = link, true
    end
  end
  return certain, linked
end

-- windowd's Chrome windows, each with what its title says of it.
function M.parse(windows)
  local parsed = {}
  for _, w in ipairs(windows) do
    if w.appBundleId == chrome.BUNDLE_ID then
      local title, profile, media = chrome.parseWindowTitle(w.title)
      table.insert(parsed, {
        id = w.id,
        title = title,
        profile = profile,
        bucket = profile or "",
        -- What windowd has for a window with no title is the app's name.
        isUntitled = w.title == "" or w.title == w.appName,
        isIncognito = profile == "Incognito",
        isMinimized = w.isMinimized == true,
        isFullscreen = w.isFullscreen == true,
        isCurrent = w.isCurrent == true,
        media = media,
      })
    end
  end
  return parsed
end

-- M.parse's windows against `profiles` (profileKey -> snapshot), given the
-- `names` of Chrome's windows by its own ids, and the `bindings` and `links`
-- remembered from earlier calls; `partial` as relink's:
--   matches  window id -> { audible = <boolean> }, for each window an extension
--            window was found for; with its `title` and its `profile` (or nil)
--            too where windowd had no title
--   learned  profileKey -> profile suffix, the pairings that hold without
--            `bindings`
--   notes    what to log: the ties it would not guess at, and the windows with
--            no title and no link
--   links    all to remember now
--   leftOver the windows left over, by id and title, where some are on both
--            sides, as when one was named since `names` was read; else nil
function M.match(parsed, profiles, names, bindings, links, partial)
  local regularBuckets, incognitoWindows = {}, {}
  for _, p in ipairs(parsed) do
    if p.isIncognito then
      table.insert(incognitoWindows, p)
    elseif not p.isUntitled then
      regularBuckets[p.bucket] = regularBuckets[p.bucket] or {}
      table.insert(regularBuckets[p.bucket], p)
    end
  end

  local regularExt, incognitoExt, reportedById = {}, {}, {}
  local profileKeys = {}
  for pk, snap in pairs(profiles) do
    local reg = {}
    for _, reported in ipairs(snap.windows) do
      local ew = withTitle(reported, names)
      reportedById[ew.id] = ew
      table.insert(ew.incognito and incognitoExt or reg, ew)
    end
    if #reg > 0 then
      regularExt[pk] = reg
      table.insert(profileKeys, pk)
    end
  end
  table.sort(profileKeys)

  local bucketKeys = {}
  for bk in pairs(regularBuckets) do
    table.insert(bucketKeys, bk)
  end
  table.sort(bucketKeys)

  local pairMetrics = {}
  for _, pk in ipairs(profileKeys) do
    pairMetrics[pk] = {}
    for _, bk in ipairs(bucketKeys) do
      local _, count, score = matchBucket(regularBuckets[bk], regularExt[pk])
      pairMetrics[pk][bk] = { count = count, score = score }
    end
  end
  local assigned, learned = assignProfiles(profileKeys, bucketKeys, pairMetrics, bindings)

  -- The windows that may be one another's.
  local sides = { { windows = incognitoWindows, reported = incognitoExt } }
  for _, pk in ipairs(profileKeys) do
    if assigned[pk] then
      table.insert(sides, { windows = regularBuckets[assigned[pk]], reported = regularExt[pk] })
    end
  end

  local linked
  links, linked = relink(links, certainLinks(sides), parsed, reportedById, partial)
  local matches, notes = {}, {}
  for _, p in ipairs(parsed) do
    local link = links[tostring(p.id)]
    if link then
      local ew = reportedById[link.window]
      local entry = { audible = ew.anyTabAudible }
      if p.isUntitled then
        entry.title, entry.profile = ew.title, link.profile
      end
      matches[p.id] = entry
    elseif p.isUntitled then
      table.insert(notes, string.format("no title for window %d, nor was it known before", p.id))
    end
  end

  for _, side in ipairs(sides) do
    local matched, _, _, sideNotes = matchBucket(without(side.windows, matches), without(side.reported, linked))
    for id, entry in pairs(matched) do
      matches[id] = entry
    end
    table.move(sideNotes, 1, #sideNotes, #notes + 1, notes)
  end

  local leftOver, reportedCount = {}, 0
  for _, p in ipairs(parsed) do
    if not matches[p.id] then
      table.insert(leftOver, p.id .. " " .. p.title)
    end
  end
  table.sort(leftOver)
  for _ in pairs(reportedById) do
    reportedCount = reportedCount + 1
  end
  local onBothSides = #leftOver > 0 and #parsed - #leftOver < reportedCount
  return matches, learned, notes, links, onBothSides and table.concat(leftOver, "\n") or nil
end

return M
