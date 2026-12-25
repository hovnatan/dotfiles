// Global microphone mute and push-to-talk on Option-M:
//
//   live   --press--> muted at once (the release changes nothing)
//   muted  --press--> live at once; released within HOLD it stays live (a tap),
//                     held longer it is muted again on release (push-to-talk)
//
// Every input goes at once (mic_inputs.js). A microphone plugged in or made the default
// while muted is muted too, and a mute set elsewhere on the default one shows here.
//
// Menu bar: "Mic" while live, a gray pill MUTE while muted, a red one TALK while Option-M
// is held from muted. A click toggles. From a shell:
//   hs2 --no-prompt <<<'require("~/.config/Hammerspoon2/mic_mute.js").toggle()'
const HOLD = 0.25;
const VOLUME = 0.25;
const TOAST = 0.8;
const PUSH_TO_TALK_TOAST = 3600;

const log = require('./event_log.js').create('mic_mute');
const { fail, guarded } = require('./failure.js').create('mic_mute', log);
const inputs = require('./mic_inputs.js').create(fail, log);
const pill = require('./menubar_pill.js');
const shortcuts = require('./shortcuts.js');
const theme = require('./ui_theme.js');
const toast = require('./toast.js');

let muted = false;
let press = null; // { talking, at, timer } while Option-M, pressed when muted, is held
let watched = null; // the default input
let sound = null;
let shownToast = null;

const { menu, show } = pill.create('mic_mute');
const deviceName = () => hs.audiodevice.defaultInputDevice()?.name ?? 'none';

const FACES = {
  muted: { says: 'Muted', title: 'MUTE', fill: theme.pillFill('muted') },
  talking: { says: 'Push to talk', title: 'TALK', fill: theme.pillFill('red') },
  live: { says: 'Live', title: 'Mic' },
  none: { says: 'No input device', title: 'Mic: --' },
};

function render() {
  let face = FACES[muted ? 'muted' : 'live'];
  if (press) face = FACES.talking;
  if (!hs.audiodevice.defaultInputDevice()) face = FACES.none;
  show(face.title, face.fill);
  menu.setTooltip(`Mic: ${face.says} (${deviceName()}): click to toggle, ⌥M tap/hold`);
}

function say(message, tone, seconds = TOAST) {
  shownToast?.close();
  shownToast = toast.show(message, { tone, seconds, fadeIn: 0.05 });
}
const sayState = (note = '') => say(`Mic ${muted ? 'muted' : 'live'}${note}`, muted ? 'edge' : 'red');

function cue(name = muted ? 'Tink' : 'Pop') {
  sound?.stop();
  sound = hs.sound.named(name);
  if (!sound) fail(`no system sound named ${name}`);
  sound.volume = VOLUME;
  sound.play();
}

function endPress() {
  press?.timer?.stop();
  press = null;
}

// Mutes or unmutes; returns whether there was a microphone to.
function set(wanted, source) {
  const why = inputs.setMuted(wanted);
  if (why) {
    log(`${source}: ${why}`);
    render();
    say('No mic available', 'amber');
    return false;
  }
  muted = wanted;
  return true;
}

function setState(wanted, source) {
  endPress();
  if (!set(wanted, source)) return;
  render();
  cue();
  sayState();
  log(`${source}: ${muted ? 'muted' : 'unmuted'} (${deviceName()})`);
}

function onPress() {
  // A press while talking: the release before it was missed, and the mic is live.
  const wasTalking = press !== null;
  endPress();
  if (!muted || wasTalking) {
    setState(true, 'hotkey');
    return;
  }
  if (!set(false, 'hotkey')) return;
  // muted is what a release goes back to.
  muted = true;
  press = { talking: false, at: Date.now() };
  press.timer = hs.timer.doAfter(HOLD, () =>
    guarded(() => {
      press.talking = true;
      say('Push to talk', 'red', PUSH_TO_TALK_TOAST);
      log(`push-to-talk: live (${deviceName()})`);
    }),
  );
  render();
  cue('Pop');
}

function onRelease() {
  if (!press) return;
  const { talking, at } = press;
  endPress();
  if (talking) {
    // Muted again first: the rest only says so.
    const why = inputs.setMuted(true);
    muted = true;
    render();
    cue();
    sayState();
    log(`push-to-talk: over after ${((Date.now() - at) / 1000).toFixed(2)} s (${why ?? deviceName()})`);
    return;
  }
  muted = false;
  render();
  sayState();
  log(`hotkey: unmuted (${deviceName()})`);
}

// The default input was muted or unmuted, or its volume moved, by something else.
function onInputChange() {
  if (inputs.isApplying() || press || !watched) return;
  const actual = inputs.isMuted(watched);
  if (actual === muted) return;
  muted = actual;
  render();
  sayState(' (external)');
  log(`external: ${watched.name} ${muted ? 'muted' : 'live'}`);
}
const inputChanged = () => guarded(onInputChange);

function watchDefault() {
  const device = hs.audiodevice.defaultInputDevice();
  if (device?.uid === watched?.uid) return;
  for (const event of ['min', 'vmin']) {
    watched?.off(event, inputChanged);
    device?.on(event, inputChanged);
  }
  watched = device;
}

function onDevices(event) {
  watchDefault();
  if (muted && !press) {
    const why = inputs.setMuted(true);
    log(`audio ${event}: muted what is there now (${why ?? deviceName()})`);
  } else if (!press && watched && inputs.isMuted(watched)) {
    muted = true;
    log(`audio ${event}: the new default ${watched.name} is muted`);
  } else {
    log(`audio ${event}: default is ${deviceName()}`);
  }
  render();
}
for (const event of ['dIn', 'dev+', 'dev-']) hs.audiodevice.on(event, () => guarded(onDevices, event));

// A lock or a sleep can swallow the release of a held Option-M: no live microphone behind it.
function onAway() {
  if (!press) return;
  endPress();
  inputs.setMuted(true);
  muted = true;
  shownToast?.close();
  render();
  log('screen lock or sleep while talking: muted again');
}
hs.power.on('screensDidLock', () => guarded(onAway));
hs.power.on('systemWillSleep', () => guarded(onAway));

const toggle = () => setState(!muted, 'toggle');
menu.setClickCallback(() => guarded(toggle));
shortcuts.bind(
  ['alt'],
  'm',
  { group: 'Global', desc: 'Mic mute (tap: unmute, hold: push-to-talk)' },
  () => guarded(onPress),
  () => guarded(onRelease),
);

watchDefault();
muted = watched !== null && inputs.isMuted(watched);
render();
log(`loaded: ${muted ? 'muted' : 'live'} (${deviceName()})`);

module.exports = {
  toggle,
  status: () => ({ muted, device: deviceName() }),
};
