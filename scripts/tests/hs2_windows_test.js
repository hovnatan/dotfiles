// Hammerspoon 2's windows.js: the order windows were last used in, the Dwell, and the
// order kept across loads.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const { settled, world } = d;

const CHROME = 'com.google.Chrome';
const ids = (windows) => windows.ofApp(CHROME).map((win) => win.id);
const use = (id) => {
  d.focusEvents(id);
  d.runTimers(2);
};
const SETTLE = 0.3;
const SAVED = (session) => ({ 'windows.order': JSON.stringify({ session, ids: [104, 103] }) });

async function main() {
  await test('a window used for the Dwell leads; one glanced at goes behind the used', () => {
    const windows = d.load('windows.js');
    d.runTimers(2);
    use(103);
    d.focusEvents(104);
    d.focusEvents(101);
    assert.deepEqual(ids(windows), [101, 103, 104, 102]);
  });

  await test('the focus leaving before the Dwell ends stops it', () => {
    d.load('windows.js');
    d.focusEvents(null);
    assert.equal(world.timers.length, 0);
  });

  await test('only the window with the focus is current', () => {
    const windows = d.load('windows.js');
    assert.deepEqual(
      windows.ofApp(CHROME).map((win) => win.isCurrent),
      [true, false, false, false],
    );
    d.focusEvents(null);
    assert(windows.ofApp(CHROME).every((win) => !win.isCurrent));
  });

  await test('every window is listed with its title, app and state', () => {
    const windows = d.load('windows.js', {
      windows: [d.window(101), d.window(201, { application: d.slack, title: undefined, isMinimized: true })],
    });
    assert.deepEqual(windows.all(), [
      {
        id: 101,
        title: 'Window 101',
        appName: 'Google Chrome',
        appBundleId: CHROME,
        isMinimized: false,
        isCurrent: true,
      },
      {
        id: 201,
        title: '',
        appName: 'Slack',
        appBundleId: d.slack.bundleID,
        isMinimized: true,
        isCurrent: false,
      },
    ]);
    assert(windows.leadsWithCurrent(windows.all()));
    d.focusEvents(null);
    assert(!windows.leadsWithCurrent(windows.all()));
    assert(!windows.leadsWithCurrent([]));
  });

  await test('windows Hammerspoon 2 forgets under the lock screen are kept, and come forward', () => {
    const windows = d.load('windows.js');
    const before = world.windows;
    world.locked = true;
    world.windows = [];
    for (const win of before) win.role = null;
    d.tell('screensDidLock');
    assert.equal(windows.all().length, 4);
    for (const win of before) win.role = 'AXWindow';
    world.locked = false;
    d.tell('screensDidUnlock');
    assert.deepEqual(ids(windows), [101, 102, 103, 104]);
    assert(d.logged('unlocked: 4 of 4 windows still there'));
    windows.focus(103);
    assert.deepEqual(world.focused, [103]);
  });

  await test('coming to another Space has its windows listed a moment later', () => {
    const windows = d.load('windows.js');
    world.windows.push(d.window(105));
    d.tell('spaceChange');
    d.tell('spaceChange');
    assert.equal(world.timers.filter(({ seconds }) => seconds === SETTLE).length, 1);
    d.runTimers(SETTLE);
    assert.equal(windows.all().length, 5);
  });

  await test('a window found later than that is listed after the next Dwell', () => {
    const windows = d.load('windows.js');
    world.windows.push(d.window(105));
    use(103);
    world.locked = true;
    world.windows = [];
    assert.equal(windows.all().length, 5);
  });

  await test('a window that has closed goes at once, one its app keeps out of sight a moment later', () => {
    const windows = d.load('windows.js');
    const [, closed, hidden] = world.windows;
    world.windows = world.windows.filter((win) => win !== closed && win !== hidden);
    closed.role = null;
    hidden.spaces = [];
    world.onWindow.windowRejected({ id: closed.id });
    world.onWindow.windowRejected({ id: hidden.id });
    assert.deepEqual(ids(windows), [101, 103, 104]);
    d.runTimers(SETTLE);
    assert.deepEqual(ids(windows), [101, 104]);
    assert.throws(() => windows.focus(102), /window 102 has closed/);
  });

  await test('the order saved in this WindowServer session is restored behind the current window', async () => {
    const windows = d.load('windows.js', { saved: SAVED('Mon Dec 21 19:20:00 2026     /System/WindowServer') });
    await settled();
    assert.deepEqual(ids(windows), [101, 104, 103, 102]);
    use(102);
    assert.deepEqual(JSON.parse(world.saved['windows.order']).ids, [102, 104, 103]);
  });

  await test('an order saved in another session is not', async () => {
    const windows = d.load('windows.js', { saved: SAVED('another') });
    await settled();
    assert.deepEqual(ids(windows), [101, 102, 103, 104]);
  });

  await test('tracked background windows cache title and minimized state from filter events', () => {
    const windows = d.load('windows.js');
    const bg = world.windows[1];
    let reads = 0;
    const title = 'Renamed';
    Object.defineProperty(bg, 'title', {
      get() {
        reads += 1;
        return title;
      },
    });
    assert.equal(windows.all().find((w) => w.id === bg.id).title, 'Window 102');
    assert.equal(reads, 0);
    world.onWindow.windowTitleChanged(bg);
    world.onWindow.windowMinimized(bg);
    let listed = windows.all().find((w) => w.id === bg.id);
    assert.deepEqual([listed.title, listed.isMinimized, reads], ['Renamed', true, 1]);
    world.onWindow.windowUnminimized(bg);
    listed = windows.all().find((w) => w.id === bg.id);
    assert.deepEqual([listed.isMinimized, reads], [false, 1]);
  });

  await test('no WindowServer in what ps lists is alerted', async () => {
    d.load('windows.js', { ps: 'STARTED COMM\n' });
    await settled();
    assert.equal(world.alerts.length, 1);
    assert(world.alerts[0].includes('ps lists no WindowServer'), world.alerts[0]);
  });

  finish();
}

void main();
