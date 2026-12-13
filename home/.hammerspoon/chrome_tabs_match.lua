-- Which extension window (chrome_tabs.lua's snapshots) is which macOS Chrome
-- window (windowd's). Kept free of hs.*, so it runs under plain Lua.
--
-- Chrome's extension API exposes its own window ids, not macOS CGWindowIDs, and
-- does not expose profile names. Matching therefore binds each extension
-- profileKey to a macOS profile suffix 1-to-1 using all windows in that profile,
-- prefers the bindings it is handed, and refuses to guess on a tie between
-- windows with different firstGroups.
local chrome = require("chrome")

local M = {}

-- The group a window is labelled by: the first of its named ones in strip order.
local function firstGroup(ew)
  return ew.groups[1]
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
          matched[parsedList[i].id] = { firstGroup = firstGroup(extList[j]), audible = extList[j].anyTabAudible }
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
              matched[parsedList[i].id] = { firstGroup = sharedGroup, audible = allAudible }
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
-- is tried: chrome_tabs.lua keeps the profiles few.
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
      if not usedBucket[bk] and m.count > 0 then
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

-- M.parse's windows against `profiles` (profileKey -> snapshot):
--   matches  window id -> { firstGroup = <name or nil>, audible = <boolean> },
--            for each window an extension window was found for
--   learned  profileKey -> profile suffix, the pairings that hold without
--            `bindings` (those remembered from earlier calls)
--   notes    what to log: the ties it would not guess at
function M.match(parsed, profiles, bindings)
  local regularBuckets = {}
  local incognitoWindows = {}
  for _, p in ipairs(parsed) do
    if p.isIncognito then
      table.insert(incognitoWindows, p)
    else
      regularBuckets[p.bucket] = regularBuckets[p.bucket] or {}
      table.insert(regularBuckets[p.bucket], p)
    end
  end

  local regularExt = {}
  local incognitoExt = {}
  local profileKeys = {}
  for pk, snap in pairs(profiles) do
    local reg = {}
    for _, ew in ipairs(snap.windows) do
      if ew.incognito then
        table.insert(incognitoExt, ew)
      else
        table.insert(reg, ew)
      end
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

  local matches, learned, notes = {}, {}, {}
  local function take(bucketMatches, bucketNotes)
    for id, entry in pairs(bucketMatches) do
      matches[id] = entry
    end
    for _, note in ipairs(bucketNotes) do
      table.insert(notes, note)
    end
  end

  if #profileKeys > 0 and #bucketKeys > 0 then
    local pairMetrics = {}
    for _, pk in ipairs(profileKeys) do
      pairMetrics[pk] = {}
      for _, bk in ipairs(bucketKeys) do
        local matched, count, score, bucketNotes = matchBucket(regularBuckets[bk], regularExt[pk])
        pairMetrics[pk][bk] = { matched = matched, count = count, score = score, notes = bucketNotes }
      end
    end

    local assigned
    assigned, learned = assignProfiles(profileKeys, bucketKeys, pairMetrics, bindings)
    for pk, bk in pairs(assigned) do
      take(pairMetrics[pk][bk].matched, pairMetrics[pk][bk].notes)
    end
  end

  if #incognitoWindows > 0 and #incognitoExt > 0 then
    local incMatches, _, _, incNotes = matchBucket(incognitoWindows, incognitoExt)
    take(incMatches, incNotes)
  end

  return matches, learned, notes
end

return M
