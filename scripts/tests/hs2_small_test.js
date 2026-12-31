// Hammerspoon 2's shortcuts.js, clear_notifications.js, toast.js and shutdown.js.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { world } = d;

const PASS_DELAY = 0.4;

test('shortcuts: keys are written as macOS does, and found by id', () => {
  const shortcuts = ui.load('shortcuts.js');
  shortcuts.bind(['shift', 'cmd', 'ctrl'], 'left', { group: 'Global', desc: 'x', id: 'one' }, () => {});
  shortcuts.bind([], 'f5', { group: 'Global', desc: 'y', id: 'two' }, () => {});
  assert.deepEqual(['one', 'two'].map(shortcuts.keysFor), ['⌃⇧⌘←', 'F5']);
  assert.throws(() => shortcuts.keysFor('three'), /nothing registered as three/);
  assert.throws(() => shortcuts.register({ group: 'Global', keys: 'X', desc: 'z', id: 'one' }), /registered twice/);
  assert.throws(() => shortcuts.register({ group: 'Global', keys: 'X' }), /desc must be/);
  assert.throws(() => shortcuts.bind(['hyper'], 'x', { group: 'G', desc: 'd' }, () => {}), /unknown modifier/);
});

test('shortcuts: one that something else holds throws, and is not listed', () => {
  const shortcuts = ui.load('shortcuts.js', { takenKeys: ['alt+0'] });
  assert.throws(() => shortcuts.bind(['alt'], '0', { group: 'Global', desc: 'x' }, () => {}), /could not bind ⌥0/);
  assert.deepEqual(shortcuts.list(), []);
});

test('shortcuts: listed with the names of their modifiers, hotkeys bound elsewhere last', () => {
  const shortcuts = ui.load('shortcuts.js');
  shortcuts.register({ group: 'Global', keys: 'A', desc: 'a' });
  shortcuts.register({ group: 'HUD', keys: 'B', desc: 'b' });
  shortcuts.bind(['alt'], 'c', { group: 'Global', desc: 'c' }, () => {});
  hs.hotkey.bind(['cmd'], 'd', () => {});
  shortcuts.register({ group: 'Global', keys: 'Left ⌘', desc: 'e' });
  assert.deepEqual(shortcuts.list(), [
    { group: 'Global', keys: 'A', desc: 'a', names: '' },
    { group: 'HUD', keys: 'B', desc: 'b', names: '' },
    { group: 'Global', keys: '⌥C', desc: 'c', names: 'alt option' },
    { group: 'Global', keys: 'Left ⌘', desc: 'e', names: 'cmd command' },
    { group: 'Other', keys: '⌘D', desc: '(unlabeled hotkey)', names: 'cmd command' },
  ]);
});

const ALERT = 'AXNotificationCenterAlert';
const STACK = 'AXNotificationCenterAlertStack';
let banners;
const banner = (subrole, name, { stays = false } = {}) => {
  const one = {
    subrole,
    elementDescription: name,
    children: () => [],
    actionNames: () => ['AXPress', 'Name:Show\nTarget:0x0', 'Name:Close\nTarget:0x0', 'Name:Clear All\nTarget:0x0'],
    performAction(action) {
      world.pressed.push(`${name} ${action.match(/Name:(.*)/)[1]}`);
      if (!stays) banners = banners.filter((other) => other !== one);
    },
  };
  return one;
};
function loadBanners(list, running = true) {
  banners = list;
  const module = ui.load('clear_notifications.js', { pressed: [] });
  const group = { children: () => banners };
  const center = { attributeValue: (name) => (name === 'AXWindows' ? [{ children: () => [group] }] : null) };
  hs.application.matchingBundleID = () => (running ? { axElement: () => center } : null);
  return module;
}

test('banners: each is closed, a stack cleared, those queued behind in the next pass', () => {
  const module = loadBanners([banner(ALERT, 'mail'), banner(STACK, 'chat')]);
  assert.equal(module.bannersIfRunning().length, 2);
  world.hotkeys['alt+0'].pressed();
  assert.deepEqual(world.pressed, ['mail Close', 'chat Clear All']);
  banners = [banner(ALERT, 'late')];
  d.runTimers(PASS_DELAY);
  d.runTimers(PASS_DELAY);
  assert.equal(world.pressed.at(-1), 'late Close');
  assert(d.logged('cleared in 2 passes'));
  assert.deepEqual(world.alerts, []);
});

test('banners: those that stay are named, and no Notification Center is alerted', () => {
  loadBanners([banner(ALERT, 'stuck', { stays: true })]).clearAll();
  for (let i = 0; i < 3; i += 1) d.runTimers(PASS_DELAY);
  assert.match(world.alerts[0], /1 banner\(s\) left after 3 passes: stuck/);
  const module = loadBanners([], false);
  assert.equal(module.bannersIfRunning(), null);
  world.hotkeys['alt+0'].pressed();
  assert.match(world.alerts[0], /not running/);
});

test('banners: the count is of the last reading, none once cleared, null when unreadable', () => {
  const module = loadBanners([banner(ALERT, 'mail'), banner(STACK, 'chat')]);
  assert.equal(module.count(), 0);
  assert.deepEqual([module.refresh(), module.count(), module.refresh()], [true, 2, false]);
  world.hotkeys['alt+0'].pressed();
  assert.equal(module.count(), 0);
  hs.application.matchingBundleID = () => {
    throw new Error('no answer');
  };
  assert.deepEqual([module.refresh(), module.count()], [true, null]);
  assert(d.logged('could not be read: no answer'));
});

test('toasts: each goes under those still up, takes no click, and goes in its time', () => {
  const toast = ui.load('toast.js');
  const first = toast.show('one', { seconds: 5 });
  toast.show('two', { seconds: 9, tone: 'red' });
  const [a, b] = world.canvases;
  assert(b.frame.y >= a.frame.y + a.frame.h);
  assert.deepEqual(a.set.ignoreMouseEvents, [true]);
  assert.notDeepEqual(a.elements[0].fillColor, b.elements[0].fillColor);
  first.close();
  first.close();
  assert(a.destroyed && !b.destroyed);
  d.runTimers(9);
  assert(b.destroyed);
  assert.throws(() => toast.show('x', { tone: 'loud' }), /unknown tone/);
  world.screens = [];
  toast.show('no display').close();
});

test('shutdown: the last step added runs first, and one that throws stops none', () => {
  const shutdown = ui.load('shutdown.js');
  const ran = [];
  shutdown.add(() => ran.push('first'));
  shutdown.add(() => {
    throw new Error('expected by the test');
  });
  shutdown.add(() => ran.push('last'));
  const { error } = console;
  console.error = () => {};
  hs.onShutdown();
  console.error = error;
  assert.deepEqual(ran, ['last', 'first']);
});

finish();
