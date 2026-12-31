// Hammerspoon 2's mic_mute.js and mic_inputs.js: Option-M tapped and held, inputs with and
// without a mute of their own, and changes made elsewhere.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { world } = d;
const { toasts } = ui;

const HOLD = 0.25;
const KEY = 'alt+m';

// An input as macOS shows it: with no mute control it reads false and takes a new value
// without a word.
function input(name, { mute = true, muted = false, volume = 0.6, stuck = false, transportType = 'usb' } = {}) {
  const heard = {};
  let isMuted = muted;
  let level = volume;
  return {
    name,
    uid: name,
    transportType,
    heard,
    stick: (to = true) => {
      stuck = to;
    },
    get inputMuted() {
      return mute && isMuted;
    },
    set inputMuted(to) {
      if (mute && !stuck) isMuted = to;
    },
    get inputVolume() {
      return level;
    },
    set inputVolume(to) {
      if (level !== null && !stuck) level = to;
    },
    on: (event, fn) => {
      heard[event] = fn;
    },
    off: (event) => delete heard[event],
  };
}

const load = (inputs, setup = {}) => ui.load('mic_mute.js', { inputs, ...setup });
const press = () => world.hotkeys[KEY].pressed();
const release = () => world.hotkeys[KEY].released();
const menu = () => world.menus.mic_mute;
const face = () => menu().title ?? menu().set.setIcon[0].elements[1].text;

test('it starts as the default input is', () => {
  load([input('a')]);
  assert.equal(face(), 'Mic');
  load([input('a', { muted: true })]);
  assert.equal(face(), 'MUTE');
  load([]);
  assert.equal(face(), 'Mic: --');
});

test('from live a press mutes every input at once, and the release changes nothing', () => {
  const inputs = [input('a'), input('b')];
  load(inputs);
  press();
  assert(inputs.every((one) => one.inputMuted));
  assert.deepEqual([face(), toasts(), world.sounds], ['MUTE', ['Mic muted'], ['Tink']]);
  world.now += 1;
  release();
  assert(inputs.every((one) => one.inputMuted));
});

test('from muted a tap makes it live and leaves it so', () => {
  const inputs = [input('a', { muted: true })];
  load(inputs);
  press();
  assert.deepEqual([inputs[0].inputMuted, face()], [false, 'TALK']);
  release();
  assert.deepEqual([inputs[0].inputMuted, face()], [false, 'Mic']);
  d.runTimers(HOLD);
  assert.equal(face(), 'Mic');
});

test('from muted a hold is push-to-talk: muted again on the release', () => {
  const inputs = [input('a', { muted: true })];
  load(inputs);
  press();
  d.runTimers(HOLD);
  assert.deepEqual(toasts(), ['Push to talk']);
  release();
  assert.deepEqual([inputs[0].inputMuted, face(), toasts()], [true, 'MUTE', ['Mic muted']]);
});

test('an input with no mute goes to volume 0 and back; one with neither is skipped', () => {
  const gain = input('gain', { mute: false, volume: 0.4 });
  const virtual = input('virtual', { mute: false, volume: null });
  const mic = load([gain, virtual]);
  mic.toggle();
  assert.equal(gain.inputVolume, 0);
  assert(d.logged('skipping virtual: no mute or gain control'));
  mic.toggle();
  assert.equal(gain.inputVolume, 0.4);
  assert.deepEqual(world.alerts, []);
});

test('an input that refuses is alerted: a mute that did not take must not pass for one', () => {
  load([input('a'), input('b', { stuck: true })]);
  press();
  assert.match(world.alerts[0], /could not mute: b/);
});

test('a virtual input that refuses is skipped: it is no microphone', () => {
  const loopback = input('loopback', { stuck: true, transportType: 'virtual' });
  load([input('a'), loopback]);
  press();
  assert.deepEqual([world.alerts, face()], [[], 'MUTE']);
  assert(d.logged('skipping loopback: virtual, and refuses'));
});

test('with no input to mute it says so', () => {
  load([]);
  press();
  assert.deepEqual(toasts(), ['No mic available']);
  load([input('virtual', { mute: false, volume: null })]);
  press();
  assert.deepEqual([toasts(), face()], [['No mic available'], 'Mic']);
});

test('one plugged in while muted is muted; a new default already muted shows here', () => {
  const mic = load([input('a')]);
  mic.toggle();
  const added = input('b');
  world.inputs.push(added);
  d.tell('dev+');
  assert(added.inputMuted);

  load([input('a'), input('b', { muted: true })]);
  world.defaultInput = 1;
  d.tell('dIn');
  assert.equal(face(), 'MUTE');
});

test('a mute set elsewhere on the default input shows here, and on the old one no longer', () => {
  const [a, b] = [input('a'), input('b')];
  load([a, b]);
  a.inputMuted = true;
  a.heard.min();
  assert.deepEqual([face(), toasts()], ['MUTE', ['Mic muted (external)']]);
  world.defaultInput = 1;
  d.tell('dIn');
  assert.deepEqual([Object.keys(a.heard), Object.keys(b.heard)], [[], ['min', 'vmin']]);
});

test('a click on the menu bar toggles, and ends a hold under way', () => {
  const inputs = [input('a', { muted: true })];
  load(inputs);
  press();
  menu().set.setClickCallback[0]();
  assert(!world.timers.some(({ seconds }) => seconds === HOLD));
  release();
  assert.equal(inputs[0].inputMuted, false);
});

test('a lock or a sleep while talking mutes again: the release never comes', () => {
  for (const event of ['screensDidLock', 'systemWillSleep']) {
    const inputs = [input('a', { muted: true })];
    load(inputs);
    press();
    d.runTimers(HOLD);
    d.tell(event);
    assert.deepEqual([inputs[0].inputMuted, face()], [true, 'MUTE']);
  }
});

test('a release that was missed: the next press mutes', () => {
  const inputs = [input('a', { muted: true })];
  load(inputs);
  press();
  d.runTimers(HOLD);
  press();
  assert.deepEqual([inputs[0].inputMuted, face()], [true, 'MUTE']);
});

// Holds Option-M from muted until it is push-to-talk, then has these inputs refuse the mute.
function talkThenStick(inputs, sticking) {
  const mic = load(inputs);
  press();
  d.runTimers(HOLD);
  for (const one of sticking) one.stick();
  return mic;
}

test('a release that cannot mute shows live, and the next press mutes', () => {
  const a = input('a', { muted: true });
  const mic = talkThenStick([a], [a]);
  release();
  assert.match(world.alerts[0], /could not mute: a/);
  assert.deepEqual([face(), toasts(), mic.status().muted], ['Mic', ['Mic live'], false]);
  press();
  assert.deepEqual([world.alerts.length, face()], [2, 'Mic']);
  release();
  a.stick(false);
  press();
  assert.deepEqual([a.inputMuted, face(), mic.status().muted], [true, 'MUTE', true]);
});

test('a release that one input of two refuses shows live too, whatever the default one says', () => {
  const [a, b] = [input('a', { muted: true }), input('b', { muted: true })];
  talkThenStick([a, b], [b]);
  release();
  a.heard.min();
  assert.deepEqual([a.inputMuted, b.inputMuted, face()], [true, false, 'Mic']);
  b.stick(false);
  press();
  assert.deepEqual([b.inputMuted, face()], [true, 'MUTE']);
});

test('a lock that cannot mute shows live, and a click mutes', () => {
  const a = input('a', { muted: true });
  const mic = talkThenStick([a], [a]);
  d.tell('screensDidLock');
  assert.equal(face(), 'Mic');
  a.stick(false);
  mic.toggle();
  assert.deepEqual([a.inputMuted, face()], [true, 'MUTE']);
});

test('after a release that cannot mute, a mute set elsewhere shows', () => {
  const a = input('a', { muted: true });
  talkThenStick([a], [a]);
  release();
  a.stick(false);
  a.inputMuted = true;
  a.heard.min();
  assert.equal(face(), 'MUTE');
});

test('one plugged in while muted that refuses shows live, also at the next device change', () => {
  load([input('a', { muted: true })]);
  const added = input('b', { stuck: true });
  world.inputs.push(added);
  d.tell('dev+');
  assert.match(world.alerts[0], /could not mute: b/);
  assert.equal(face(), 'Mic');
  d.tell('dIn');
  assert.equal(face(), 'Mic');
});

finish();
