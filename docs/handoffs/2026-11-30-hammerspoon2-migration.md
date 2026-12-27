# Notes: from Hammerspoon 1 to Hammerspoon 2

**Done 2026-12-25, on Hammerspoon 2.0.0; rechecked 2026-12-26 against the source changes
in 2.0.1, which fix none of this.** Everything runs from
`home/.config/Hammerspoon2/`; Hammerspoon 1's config and windowd are gone (the commit
that removed `home/.hammerspoon/` has the last of both). What follows is what 2.0.1
lacks or does unasked, and what stands in for it here: check it again at an upgrade.

## Windows

- **A lock empties its list.** Under the lock screen apps show accessibility no windows,
  and Hammerspoon 2 forgets those it had. `windows.js` keeps each window it was given
  and asks that one whether it is still there. After a lock with 22 windows,
  Hammerspoon listed 18 and `windows.js` 22, and one of the four came forward.
- **After a start or a config reload, windows on other Spaces can be missing** until
  their Space is next shown. It looks for them among an app's first 2,000 accessibility
  elements (`maxProbedElementID` in `AXAppWorker.swift`); Chrome's were at 14,935 and
  up. Nothing stands in for this. windowd, tried again on 2026-12-25, has the same gap
  after a start of its own: AltTab's search stops after 250 ms, at element 10,760 there,
  and the last of Chrome's came at 414 ms.

## Panels

- **No glass, and no native modules.** A process of our own draws it behind the panel:
  `scripts/macos/glass_backdrop.swift`, driven by `glass.js`.
- **A hidden page does not paint**, so the next opening would flash the last one's rows.
  `panel.js` blanks the page before it hides the window.
- **Windows have no transparency**, and the glass, another process, can be a frame off the
  page. `panel.js` has it come first and go last, so no rows show without it.
- **The page's `blur` does not always come** when another app is clicked; `panel.js`
  also watches which app comes forward.

## The rest

- **`hs.task` drops output that is not UTF-8 chunk by chunk**, a character split between
  two included, and its `environment` replaces the whole one. `run.js` goes through
  temporary files.
- **`hs.audiodevice` reads `inputMuted` as false, and takes a new value without a word,
  on an input with no mute.** `mic_inputs.js` reads each change back.
- **Key events do not say they are repeats.** `ghostty_upload.js` watches for the key
  coming up.
- **`hs.urlevent` does not name the app a link came from.** `url_dispatcher.js` goes by
  the app in front before.
- **`require` keeps what it loaded, by path**, `/tmp` scripts included: rerun one under
  another name.
