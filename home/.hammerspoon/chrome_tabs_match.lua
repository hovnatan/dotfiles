-- Which extension window (chrome_tabs.lua's snapshots) is which macOS Chrome
-- window (windowd's). Kept free of hs.*, so it runs under plain Lua.
--
-- Chrome's extension API exposes its own window ids, not macOS CGWindowIDs, and
-- does not expose profile names. Matching therefore binds each extension
-- profileKey to a macOS profile suffix 1-to-1 using all windows in that profile,
-- prefers the bindings it is handed, and refuses to guess on a tie between
-- windows with different firstGroups.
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

-- The group a window is labelled by: the first of its named ones in strip order.
local function firstGroup(ew)
  return ew.groups[1]
end

-- What a match says of a window found to be the extension's `ew`.
local function matchEntry(ew)
  return { firstGroup = firstGroup(ew), audible = ew.anyTabAudible }
end

local function windowScore(parsed, ew)
  if ew.incognito ~= parsed.isIncognito then
    return nil
  end
  local score
  if parsed.title == ew.activeTabTitle then
    score = 100
  elseif ew.activeTabTitle ~= "" and parsed.title:sub(1, #ew.activeTabTitle + 3) == ew.activeTabTitle .. " - " then
    -- The tab states chrome.parseWindowTitle leaves on the tab's own title
    -- (" - Pinned", " - Audio muted").
    score = 50
  else
    return nil
  end

  if parsed.activeGroup ~= nil and ew.activeTabGroup == parsed.activeGroup then
    score = score + 30
  elseif parsed.activeGroup == nil and ew.activeTabGroup == nil then
    score = score + 10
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

-- Returns the matches by window id, how many and their score, and what to log.
local function matchBucket(parsedList, extList)
  local nW, nE = #parsedList, #extList
  local scores = {}
  for i = 1, nW do
    scores[i] = {}
    for j = 1, nE do
      scores[i][j] = windowScore(parsedList[i], extList[j])
    end
  end

  local usedW, usedE = {}, {}
  local matched = {}
  local matchedCount, totalScore = 0, 0
  local notes = {}

  while true do
    local bestScore = nil
    for i = 1, nW do
      if not usedW[i] then
        for j = 1, nE do
          if not usedE[j] and scores[i][j] and (bestScore == nil or scores[i][j] > bestScore) then
            bestScore = scores[i][j]
          end
        end
      end
    end
    if not bestScore then
      break
    end

    local wAdj, eAdj = {}, {}
    for i = 1, nW do
      if not usedW[i] then
        for j = 1, nE do
          if not usedE[j] and scores[i][j] == bestScore then
            wAdj[i] = wAdj[i] or {}
            table.insert(wAdj[i], j)
            eAdj[j] = eAdj[j] or {}
            table.insert(eAdj[j], i)
          end
        end
      end
    end

    -- First take any window with a single candidate at bestScore that no other
    -- single-candidate window also demands exclusively.
    local forcedCount = {}
    for i, js in pairs(wAdj) do
      if #js == 1 then
        local j = js[1]
        forcedCount[j] = (forcedCount[j] or 0) + 1
      end
    end

    local progressed = false
    for i = 1, nW do
      local js = wAdj[i]
      if js and #js == 1 and not usedW[i] then
        local j = js[1]
        if not usedE[j] and forcedCount[j] == 1 then
          usedW[i], usedE[j] = true, true
          matched[parsedList[i].id] = matchEntry(extList[j])
          matchedCount = matchedCount + 1
          totalScore = totalScore + bestScore
          progressed = true
        end
      end
    end

    if not progressed then
      -- Only tied components remain at bestScore. Resolve a component only when
      -- every candidate agrees on the same firstGroup and there are enough
      -- candidates for every window; otherwise leave the component unmatched
      -- rather than risk attaching the wrong group label.
      local seenW, seenE = {}, {}
      for startW = 1, nW do
        if wAdj[startW] and not seenW[startW] then
          local compW, compE = {}, {}
          local queue = { { kind = "w", idx = startW } }
          seenW[startW] = true
          local head = 1
          while head <= #queue do
            local item = queue[head]
            head = head + 1
            if item.kind == "w" then
              table.insert(compW, item.idx)
              for _, j in ipairs(wAdj[item.idx]) do
                if not seenE[j] then
                  seenE[j] = true
                  table.insert(queue, { kind = "e", idx = j })
                end
              end
            else
              table.insert(compE, item.idx)
              for _, i in ipairs(eAdj[item.idx]) do
                if not seenW[i] then
                  seenW[i] = true
                  table.insert(queue, { kind = "w", idx = i })
                end
              end
            end
          end

          table.sort(compW)
          table.sort(compE)
          local agreed, allAudible = true, true
          local sharedGroup = firstGroup(extList[compE[1]])
          for _, j in ipairs(compE) do
            agreed = agreed and firstGroup(extList[j]) == sharedGroup
            allAudible = allAudible and extList[j].anyTabAudible
          end

          if agreed and #compW <= #compE then
            for k = 1, #compW do
              local i, j = compW[k], compE[k]
              usedW[i], usedE[j] = true, true
              local entry = matchEntry(extList[j])
              entry.audible = allAudible
              matched[parsedList[i].id] = entry
              matchedCount = matchedCount + 1
              totalScore = totalScore + bestScore
            end
          else
            for _, i in ipairs(compW) do
              usedW[i] = true
            end
            for _, j in ipairs(compE) do
              usedE[j] = true
            end
            table.insert(
              notes,
              string.format(
                "ambiguous match for %d Chrome window(s) titled %q against %d extension window(s)",
                #compW,
                parsedList[compW[1]].title,
                #compE
              )
            )
          end
        end
      end
    end
  end

  return matched, matchedCount, totalScore, notes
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
  -- never steal each other's labels; learn only bindings unambiguous without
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

-- windowd's Chrome windows, each with what its title says of it.
function M.parse(windows)
  local parsed = {}
  for _, w in ipairs(windows) do
    if w.appBundleId == chrome.BUNDLE_ID then
      local title, profile, activeGroup, media = chrome.parseWindowTitle(w.title)
      table.insert(parsed, {
        id = w.id,
        title = title,
        profile = profile,
        bucket = profile or "",
        activeGroup = activeGroup,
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
-- `bindings` and `links` remembered from earlier calls; `partial` as relink's:
--   matches  window id -> { firstGroup = <name or nil>, audible = <boolean> },
--            for each window an extension window was found for; with its tab's
--            `title` and its `profile` (or nil) too where windowd had no title
--   learned  profileKey -> profile suffix, the pairings that hold without
--            `bindings`
--   notes    what to log: the ties it would not guess at, and the windows with
--            no title and no link
--   links    all to remember now
function M.match(parsed, profiles, bindings, links, partial)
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
    for _, ew in ipairs(snap.windows) do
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
      local entry = matchEntry(ew)
      if p.isUntitled then
        entry.title, entry.profile = ew.activeTabTitle, link.profile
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

  return matches, learned, notes, links
end

return M
