// Hammerspoon 2's cmd_tab.js over the HUD: Left Command tapped, and the hold-to-switch
// from its first key to Command coming up.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { page, key, KEYS } = ui;
const { world } = d;

const DELAY = 0.1;
const CMD = ['cmd', 'leftCmd'];
const SHIFT_CMD = ['cmd', 'leftCmd', 'shift', 'leftShift'];
const VIEWER = 'com.hovnatan.zathura.viewer';

function setUp(setup = {}) {
  ui.load('cmd_tab.js', {
    front: { ...d.chrome, pid: 23 },
    windows: [
      ...[101, 102, 103].map((id) => d.window(id)),
      ...[201, 202].map((id) => d.window(id, { application: d.slack })),
    ],
    stubs: {
      'eye_breaks.js': {
        status: () => ({ title: '3m', rows: [], lastIdleLine: '' }),
        dueBreakNow() {},
      },
      'mic_mute.js': { status: () => ({ muted: false, device: 'mic' }), toggle() {} },
      'clear_notifications.js': { bannersIfRunning: () => null, clearAll() {} },
    },
    ...setup,
  });
  page.loaded();
  return require(`${d.config}/hud.js`);
}
const flags = (list, keyCode = KEYS.cmd) => d.event('flagsChanged', { keyCode, flags: list });
const cmdUp = () => {
  flags([]);
  d.runTimers(0);
};
// A switch key down, with the windows listed.
const tab = (held = CMD, name = 'tab') => {
  const swallowed = key(name, held);
  d.runTimers(0);
  return swallowed;
};
const answer = () => page.answer({ rail: page.data().rail.length, pane: page.data().activePane });
const send = (message) => world.page.messages.hud(message);

function tap(ms, during = () => {}) {
  flags(CMD);
  during();
  world.now += ms / 1000;
  flags([]);
  d.runTimers(0);
}

test('Left Command tapped alone opens the HUD in the middle, and closes it', () => {
  const hud = setUp();
  tap(100);
  assert(hud.isOpen());
  const { x, w } = world.page.frame;
  assert(Math.abs(x + w / 2 - 960) <= 1);
  tap(100);
  assert(!hud.isOpen());
});

test('a chord, a click, a long hold and Right Command do not', () => {
  const hud = setUp();
  tap(100, () => assert(!key('v', CMD)));
  tap(100, () => d.event('leftMouseDown'));
  tap(100, () => flags(SHIFT_CMD, 56));
  tap(400);
  flags(['cmd', 'rightCmd'], 54);
  flags([], 54);
  d.runTimers(0);
  assert(!hud.isOpen());
});

test('a flick brings the window before forward with no HUD', () => {
  setUp();
  assert(tab());
  cmdUp();
  assert.deepEqual(world.focused, [102]);
  d.runTimers(DELAY);
  assert(page.parked());
});

test('repeating the key steps on, wrapping; Shift steps back', () => {
  setUp();
  tab();
  tab();
  cmdUp();
  assert.deepEqual(world.focused, [103]);

  setUp();
  tab(SHIFT_CMD);
  cmdUp();
  assert.deepEqual(world.focused, [202]);
});

test('keys that come before the windows are listed count', () => {
  setUp();
  key('tab', CMD);
  key('tab', CMD);
  flags(SHIFT_CMD, 56);
  key('down', SHIFT_CMD);
  flags([]);
  assert.deepEqual(world.focused, []);
  d.runTimers(0);
  assert.deepEqual(world.focused, [103]);
});

test('held on, the HUD shows on the row stepped to, and its page has the rest', () => {
  setUp();
  tab();
  d.runTimers(DELAY);
  assert(!page.parked());
  const { activePane, panes, switchMode } = page.data();
  assert.deepEqual([activePane, panes.all_windows.selected, switchMode], ['all_windows', 1, '⌘⇥']);
  answer();
  tab();
  flags(SHIFT_CMD, 56);
  key('up', CMD);
  assert.deepEqual(page.calls(), ['moveSelection(...[1])', 'moveSelection(...[-1])', 'moveSelection(...[-1])']);
  cmdUp();
  assert.equal(page.calls().at(-1), 'commit(...[])');
  send({ action: 'commit', pane: 'all_windows', id: '103' });
  assert.deepEqual(world.focused, [103]);
});

test('let go over a row that is no window closes the HUD and runs nothing', () => {
  const hud = setUp();
  tab();
  d.runTimers(DELAY);
  cmdUp();
  send({ action: 'commit', pane: 'eye_breaks', id: 'short' });
  assert(!hud.isOpen());
  assert.deepEqual(world.focused, []);
});

test('with the HUD up already a switch turns it at once', () => {
  setUp();
  tap(100);
  tab();
  assert.equal(page.data().switchMode, '⌘⇥');
});

test('Cmd-` is over the windows of the app in front, and Tab turns it to all', () => {
  setUp({ front: { ...d.slack, pid: 24 }, hasFocus: 201 });
  tab(CMD, '`');
  d.runTimers(DELAY);
  assert.equal(page.data().activePane, 'app_windows');
  assert.equal(page.data().panes.app_windows.selected, 1);
  tab();
  assert.equal(page.data().activePane, 'all_windows');
  tab(CMD, '`');
  assert.equal(page.data().activePane, 'app_windows');
});

test("viewers with a process each are one app's windows", () => {
  const viewer = (pid) => ({ ...d.app(VIEWER, 'Zathura'), pid });
  setUp({
    front: viewer(31),
    hasFocus: 301,
    windows: [d.window(301, { application: viewer(31) }), d.window(101), d.window(302, { application: viewer(32) })],
  });
  tab(CMD, '`');
  cmdUp();
  assert.deepEqual(world.focused, [302]);
});

test('Cmd-` over an app with no window comes to nothing', () => {
  const hud = setUp({ front: { ...d.app('com.apple.mail', 'Mail'), pid: 25 } });
  tab(CMD, '`');
  cmdUp();
  tap(100);
  tab(CMD, '`');
  cmdUp();
  send({ action: 'commit', pane: 'app_windows', id: null });
  assert(!hud.isOpen());
  assert.deepEqual([world.focused, world.alerts], [[], []]);
});

test('with no window current a flick goes to the first, back to the last', () => {
  setUp({ hasFocus: null });
  tab();
  cmdUp();
  setUp({ hasFocus: null });
  tab(SHIFT_CMD);
  const last = [...world.focused];
  cmdUp();
  assert.deepEqual([last, world.focused], [[], [202]]);
});

test('Esc ends the switch, before the list, before the HUD or with it up', () => {
  for (const waits of [[], [0], [0, DELAY]]) {
    const hud = setUp();
    key('tab', CMD);
    waits.forEach(d.runTimers);
    assert(key('escape', CMD));
    d.runTimers(0);
    d.runTimers(DELAY);
    assert(!hud.isOpen());
    cmdUp();
    assert.deepEqual(world.focused, []);
  }
});

test('a pick by mouse ends the switch with Command still down', () => {
  setUp();
  tab();
  d.runTimers(DELAY);
  send({ action: 'pick', pane: 'all_windows', id: '103' });
  assert(!key('down', CMD));
  cmdUp();
  assert.deepEqual(world.focused, [103]);
});

test('windows that cannot be listed end the switch: later keys pass', () => {
  setUp();
  Object.defineProperty(world.windows[0], 'title', {
    get() {
      throw new Error('no title');
    },
  });
  key('tab', CMD);
  d.runTimers(0);
  assert.equal(world.alerts.length, 1);
  assert(!key('down', CMD));
});

test('s turns the switch to Search, shown or not, and Command can come up', () => {
  for (const waits of [[], [0], [0, DELAY]]) {
    const hud = setUp();
    key('tab', CMD);
    waits.forEach(d.runTimers);
    assert(key('s', SHIFT_CMD));
    flags([]);
    d.runTimers(0);
    assert(hud.isOpen());
    assert.equal(page.calls().at(-1), 'startSearch(...[])');
    assert.deepEqual(world.focused, []);
  }
});

test('the first of s and Command up to come before the list is the one it gets', () => {
  const hud = setUp();
  key('tab', CMD);
  flags([]);
  key('s', CMD);
  d.runTimers(0);
  assert(!hud.isOpen());
  assert.deepEqual(world.focused, [102]);
});

test('s with Control or Option is no Search, and s with no switch is left alone', () => {
  setUp();
  assert(!key('s', CMD));
  tab();
  assert(!key('s', [...CMD, 'ctrl']));
  assert(!key('s', [...CMD, 'alt']));
});

test('Tab with other modifiers, or none, is left alone', () => {
  setUp();
  for (const held of [[], ['ctrl'], [...CMD, 'alt'], ['shift']]) assert(!key('tab', held));
  assert(key('tab', [...CMD, 'capslock']));
});

finish();
