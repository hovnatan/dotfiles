// Night Shift is turned off for mpv, so a film is not tinted warm, and given back to its
// schedule afterwards. An mpv launch starts a check every CHECK seconds, which runs for as
// long as an mpv is open:
//
//   an mpv is open, first check that finds one --> night_shift.swift off
//   none is open any more                      --> night_shift.swift resume
//
// The check, not the launch, turns it off, so a run that is over at once (`mpv
// --version`) leaves the screen alone. The check, not mpv's quit, gives it back: an mpv
// without a window is a background app to macOS, whose quit is not told.
//
// `resume` turns it on if its schedule has it on at that minute, so Night Shift turned off
// by hand for a film is back on after it. `off` is asked once for a run of open mpvs: the
// schedule starting while mpv is open turns it on as usual.
const latest = require('./latest.js');
const { script } = require('./repo.js');
const { must } = require('./run.js');

const MPV = 'io.mpv';
const TIMEOUT = 30; // seconds; the script takes about 0.4
const CHECK = 2; // seconds

const log = require('./event_log.js').create('mpv_night_shift');
const { guarded, report } = require('./failure.js').create('mpv_night_shift', log);

let held = false; // `off` was asked for the mpv open now
let checkTimer = null;

// One script at a time, so a quit right after a launch cannot have its `resume` finish
// before the launch's `off`.
const ask = latest(async (verb, why) => {
  const label = `night_shift.swift ${verb}`;
  const out = await must(script('macos/night_shift.swift'), [verb], { label, timeout: TIMEOUT });
  log(`${verb} (${why}): ${out.trimEnd()}`);
}, report);

const mpvOpen = () => Boolean(hs.application.matchingBundleID(MPV));

function arm() {
  checkTimer = hs.timer.doAfter(CHECK, () => guarded(check));
}

function check() {
  checkTimer = null;
  const open = mpvOpen();
  if (open) arm();
  if (open && !held) {
    held = true;
    ask('off', 'mpv open');
  } else if (!open && held) {
    held = false;
    ask('resume', 'no mpv left');
  } else if (!open) {
    log(`left alone: mpv was gone within ${CHECK} s of its launch`);
  }
}

// An mpv started from a terminal may be told as launching alone.
for (const event of ['willLaunch', 'didLaunch']) {
  hs.application.on(event, (app) =>
    guarded(() => {
      if (app?.bundleID === MPV && !checkTimer) arm();
    }),
  );
}

// A reload mid-film: no launch is coming to start the checks.
if (mpvOpen()) {
  held = true;
  ask('off', 'mpv open at load');
  arm();
}
