// Hammerspoon 2's hud.js, hud_payload.js and hud_rail.js: what opens the HUD and where,
// what its page is given, and what its messages do. The eye breaks, the microphone and the
// banners are stood in for.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { page } = ui;
const { world } = d;

const REX = { ...d.app('com.superlogical.rex', 'Rex'), pid: 21 };
const FINDER = { ...d.app('com.apple.finder', 'Finder'), pid: 22 };
const CHROME = { ...d.chrome, pid: 23 };
const IMAGE_URL = /^url:/;

let ran;
const eye = (extra = {}) => ({
  title: '12m',
  due: null,
  snoozed: null,
  stopped: false,
  shortLength: '30s',
  longLength: '10m',
  shortWhen: 'due in 12m',
  longWhen: 'due in 1h02m',
  lastIdleLine: 'Last idle: none of a minute yet',
  rows: ['due', 'short', 'long'].map((id) => ({ id, title: `do ${id}` })),
  ...extra,
});

function setUp({ eyeStatus = eye(), banners = () => [], ...setup } = {}) {
  ran = [];
  const hud = ui.load('hud.js', {
    front: CHROME,
    apps: { 21: REX, 22: FINDER, 23: CHROME },
    stubs: {
      'eye_breaks.js': { status: () => eyeStatus, dueBreakNow: () => ran.push('due'), choose: (id) => ran.push(id) },
      'mic_mute.js': { status: () => ({ muted: true, device: 'Desk mic' }), toggle: () => ran.push('mic') },
      'clear_notifications.js': { bannersIfRunning: () => banners(), clearAll: () => ran.push('clear') },
      'night_shift.js': { toggle: () => ran.push('night') },
    },
    ...setup,
  });
  page.loaded();
  return hud;
}
const wins = (...list) => list.map(([id, application, extra]) => d.window(id, { application, ...extra }));
const send = (message) => world.page.messages.hud(message);
const tile = (id) => page.data().rail.find((one) => one.id === id);
const answer = () => page.answer({ rail: page.data().rail.length, pane: page.data().activePane });

function middle(type, fields = {}) {
  return d.event(`otherMouse${type}`, { buttonNumber: 2, location: { x: 900, y: 500 }, ...fields });
}
function middleClick(fields) {
  const down = middle('Down', fields);
  const up = middle('Up', fields);
  d.runTimers(0);
  return [down.swallowed, up.swallowed];
}

test('a middle click opens it on its up, the row before the current one under the pointer', () => {
  setUp();
  assert(middle('Down').swallowed);
  assert(middle('Dragged').swallowed);
  d.runTimers(0);
  assert(page.parked());
  assert(middle('Up').swallowed);
  d.runTimers(0);
  assert(!page.parked());
  const { panes, activePane, sizes } = page.data();
  assert.equal(activePane, 'chrome_windows');
  assert.equal(panes.chrome_windows.selected, 1);
  const inset = sizes['shell-border'] + sizes['shell-pad'];
  assert.equal(world.page.frame.y, Math.floor(500 - inset - 1.5 * sizes.row));
  assert(world.page.frame.x < 900 - sizes['rail-w']);
});

test('it is over the app under the pointer, not the one in front, and asks for 0.2 s at most', () => {
  let limit = null;
  setUp({
    windows: wins([1, CHROME], [2, FINDER], [3, FINDER]),
    elementAt() {
      limit = hs.accessibilityTimeout;
      return { pid: 22 };
    },
  });
  hs.accessibilityTimeout = 1;
  middleClick();
  assert.equal(page.data().activePane, 'app_windows');
  assert.equal(tile('app_windows').title, 'Finder');
  assert.equal(limit, 0.2);
  assert.equal(hs.accessibilityTimeout, 1);
});

test('a lookup that fails is alerted and lets the click through whole', () => {
  setUp({
    elementAt() {
      throw new Error('AX is off');
    },
  });
  assert.deepEqual(middleClick(), [false, false]);
  assert.match(world.alerts[0], /AX is off/);
  assert(page.parked());
});

test('Option and a middle click is a plain one for the app; other modifiers are left alone', () => {
  setUp();
  const down = middle('Down', { flags: ['alt', 'leftAlt'] });
  const drag = middle('Dragged', { flags: ['alt'] });
  const up = middle('Up', { flags: ['alt'] });
  assert.deepEqual(
    [down, drag, up].map((one) => [one.swallowed, one.flags]),
    Array(3).fill([false, []]),
  );
  const cmd = middle('Down', { flags: ['cmd'] });
  assert.deepEqual([cmd.swallowed, cmd.flags], [false, ['cmd']]);
  assert(!middle('Up', { flags: ['cmd'] }).swallowed);
  assert(!d.event('otherMouseDown', { buttonNumber: 3 }).swallowed);
});

test('a middle click with it up closes it, the keyboard back with the app before', () => {
  const hud = setUp();
  middleClick();
  assert.deepEqual(middleClick(), [true, true]);
  assert(!hud.isOpen());
  assert.equal(world.activated.at(-1), CHROME.bundleID);
});

test('an app with one window opens on all of them; one with none has an empty pane', () => {
  const hud = setUp({ front: FINDER, windows: wins([101, FINDER], [2, CHROME], [3, REX]) });
  hud.toggle();
  assert.equal(page.data().activePane, 'all_windows');
  assert.equal(page.data().panes.all_windows.selected, 1);
  hud.close('test');
  world.front = { ...d.app('com.apple.mail', 'Mail'), pid: 24 };
  hud.toggle();
  assert.deepEqual(page.data().panes.app_windows.rows, []);
  assert.equal(page.data().panes.app_windows.empty, 'No Mail windows');
});

test('with no window current each list opens on its first row', () => {
  const hud = setUp({ hasFocus: null });
  hud.toggle();
  assert.equal(page.data().panes.all_windows.selected, 0);
});

test('the pinned apps have a Tile each, the one in front first and once', () => {
  const hud = setUp({ windows: wins([101, CHROME], [2, CHROME], [3, REX]) });
  const lists = () =>
    page
      .data()
      .rail.filter((one) => one.pane?.endsWith('_windows'))
      .map((one) => one.id);
  hud.toggle();
  assert.deepEqual(lists(), ['chrome_windows', 'rex_windows', 'all_windows']);
  hud.close('test');
  world.front = FINDER;
  hud.toggle();
  assert.deepEqual(lists(), ['app_windows', 'rex_windows', 'chrome_windows', 'all_windows']);
});

test('the rail says how the eye breaks, the microphone and the banners stand', () => {
  setUp({ banners: () => [1, 2] }).toggle();
  assert.deepEqual([tile('eye_breaks').badge, tile('eye_breaks').badgeTone], ['12m', undefined]);
  assert.deepEqual([tile('mic_mute').badge, tile('mic_mute').sub], ['muted', 'Desk mic']);
  assert.deepEqual([tile('clear_notifications').badge, tile('clear_notifications').badgeTone], [2, 'red']);

  setUp({ eyeStatus: eye({ due: 'long', dueTone: 'purple', title: '+2m' }) }).toggle();
  assert.deepEqual([tile('eye_breaks').badge, tile('eye_breaks').badgeTone], ['+2m', 'purple']);
  assert.equal(tile('clear_notifications').badge, undefined);

  setUp({ eyeStatus: eye({ snoozed: '8m' }) }).toggle();
  assert.equal(tile('eye_breaks').title, 'Break Snoozed');
  setUp({ eyeStatus: eye({ stopped: true }) }).toggle();
  assert.equal(tile('eye_breaks').badge, 'OFF');
});

test('E and T run actions; E does nothing once the eye breaks have stopped', () => {
  setUp().toggle();
  assert.deepEqual(page.data().keys, { e: 'eye_break_due', t: 'night_shift' });
  setUp({ eyeStatus: eye({ stopped: true }) }).toggle();
  assert.deepEqual(page.data().keys, { t: 'night_shift' });
});

test('banners that cannot be read are marked so, and the HUD still opens', () => {
  setUp({
    banners() {
      throw new Error('no answer');
    },
  }).toggle();
  assert.equal(tile('clear_notifications').badge, '?');
  assert(!page.parked());
});

test('the eye-break pane has the rows and the last idle time eye_breaks.js gives', () => {
  setUp().toggle();
  const { rows, footer } = page.data().panes.eye_breaks;
  assert.deepEqual(rows, eye().rows);
  assert.match(footer, /Last idle/);
});

test('a window picked comes forward; one that has closed gives the keyboard back', () => {
  const hud = setUp();
  hud.toggle();
  send({ action: 'pick', pane: 'chrome_windows', id: '103' });
  assert.deepEqual(world.focused, [103]);
  assert(!world.activated.includes(CHROME.bundleID));
  hud.toggle();
  send({ action: 'pick', pane: 'all_windows', id: '999' });
  assert.match(world.alerts[0], /window 999 has closed/);
  assert.equal(world.activated.at(-1), CHROME.bundleID);
});

test('an action or a break picked runs after the keyboard is back', () => {
  const hud = setUp();
  for (const [message, what] of [
    [{ action: 'run', id: 'mic_mute' }, 'mic'],
    [{ action: 'run', id: 'clear_notifications' }, 'clear'],
    [{ action: 'run', id: 'eye_break_due' }, 'due'],
    [{ action: 'run', id: 'night_shift' }, 'night'],
    [{ action: 'pick', pane: 'eye_breaks', id: 'due' }, 'due'],
    [{ action: 'pick', pane: 'eye_breaks', id: 'long_snooze' }, 'long_snooze'],
  ]) {
    hud.toggle();
    send(message);
    assert.equal(ran.at(-1), what);
    assert(!hud.isOpen());
    assert.equal(world.activated.at(-1), CHROME.bundleID);
  }
  hud.toggle();
  send({ action: 'run', id: 'format_disk' });
  send({ action: 'pick', pane: 'shortcuts', id: 'x' });
  assert.equal(world.alerts.length, 2);
});

test('a page that drew something else is alerted', () => {
  setUp().toggle();
  page.answer({ rail: 1, pane: 'none' });
  assert.match(world.alerts[0], /unexpected render result/);
});

test("the Shortcuts pane lists the HUD's own keys under HUD", () => {
  setUp().toggle();
  const { groups, hint } = page.data().panes.shortcuts;
  const own = groups.find(({ name }) => name === 'HUD').items.map(({ keys }) => keys);
  for (const keys of ['R', 'C', 'S', 'Q']) assert(own.includes(keys), keys);
  assert.match(hint, /^\d+ active$/);
});

const icons = test('icons go to the page once; a plain one until the rendered is ready', async () => {
  const hud = setUp({ windows: wins([101, CHROME], [2, CHROME]) });
  hud.toggle();
  answer();
  assert.match(page.data().icons['fallback:com.google.Chrome'], IMAGE_URL);
  assert(Object.keys(page.data().icons).some((name) => name.startsWith('symbol:')));
  assert.equal(world.tasks.length, 0);
  page.drawn();
  const task = world.tasks.find(({ path }) => path.endsWith('app_icons.swift'));
  assert(task.args.includes(CHROME.bundleID));
  task.finish(0, JSON.stringify({ 'light:com.google.Chrome': 'L', 'dark:com.google.Chrome': 'D' }));
  await d.settled();
  assert.match(page.calls().at(-1), /^setIcons\(.*"light:com.google.Chrome":"L"/);
  hud.close('test');
  hud.toggle();
  assert.deepEqual(page.data().icons, {});
});

icons.then(finish);
