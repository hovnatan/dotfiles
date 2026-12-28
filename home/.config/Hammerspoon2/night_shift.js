// Night Shift, by the HUD's T: turned off while it is on, else given back to its schedule,
// which by day leaves it off. A toast says which.
const { script } = require('./repo.js');
const { must } = require('./run.js');
const toast = require('./toast.js');

const TIMEOUT = 30; // seconds; the script takes about 0.4

const log = require('./event_log.js').create('night_shift');

async function toggle() {
  const label = 'night_shift.swift toggle';
  const out = await must(script('macos/night_shift.swift'), ['toggle'], { label, timeout: TIMEOUT });
  const did = out.trimEnd();
  log(`toggle: ${did}`);
  toast.show(`Night Shift ${did}`);
}

module.exports = { toggle };
