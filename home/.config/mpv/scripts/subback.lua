-- subback.lua
--
-- LEFT seeks back. Shift+LEFT seeks back the same way; if subtitles are off,
-- it also shows them until playback is back past where it was pressed, so the
-- line just missed can be read, then hides them again. If you already watch
-- with subtitles on, it is LEFT and never touches sub-visibility.
--
-- The flash ends at a position, not after a time, so it holds while paused,
-- at any speed and through further presses of either key.
--
-- "sub-visibility is yes" alone cannot tell a flash from the user's own
-- subtitles, since a flash in progress also reads as yes. flash_until does:
--
--   flash_until == nil, subs off  -> seek, show, set flash_until  (start a flash)
--   flash_until ~= nil            -> seek only                    (our own flash)
--   flash_until == nil, subs on   -> seek only                    (user's subtitles)
--
-- No keys here: input.conf binds both by name.

local seek_amount = -5 -- seconds back
local margin = 1 -- seconds past the press position the subs stay up

local flash_until = nil

local function end_flash()
  flash_until = nil
  mp.set_property("sub-visibility", "no")
end

-- If the user toggles subtitles off mid-flash (e.g. pressing v once to hide,
-- or twice to keep them on), the flash is over and the subtitles are theirs.
mp.observe_property("sub-visibility", "bool", function(_, visible)
  if visible == false then
    flash_until = nil
  end
end)

mp.observe_property("time-pos", "number", function(_, pos)
  if flash_until and pos and pos >= flash_until then
    end_flash()
  end
end)

-- Pressing Shift+LEFT within `margin` of the end (or paused at EOF under
-- keep-open=yes) sets flash_until past the file's duration, so time-pos never
-- reaches it.
mp.observe_property("eof-reached", "bool", function(_, eof)
  if eof and flash_until then
    end_flash()
  end
end)

-- Switching files mid-flash should not leak the temporary sub-visibility=yes
-- into the next playlist item.
mp.register_event("end-file", function()
  if flash_until then
    end_flash()
  end
end)

-- relative+exact: without exact a relative seek lands on the keyframe before
-- the target, up to a keyframe interval (10 s in some rips) further back than
-- asked.
-- osd-auto: a script's command draws no seek bar unless it asks, as a key
-- bound in input.conf does.
local function seek_back()
  mp.commandv("osd-auto", "seek", seek_amount, "relative+exact")
end

mp.add_key_binding(nil, "seek-back", seek_back, { repeatable = true })

mp.add_key_binding(nil, "flash-subs-on-back", function()
  local pressed_at = mp.get_property_number("time-pos")
  seek_back()

  if pressed_at == nil or flash_until or mp.get_property_bool("sub-visibility") then
    return
  end

  flash_until = pressed_at + margin
  mp.set_property("sub-visibility", "yes")
end, { repeatable = true })
