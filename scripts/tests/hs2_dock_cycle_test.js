// Hammerspoon 2's dock_cycle.js, through the real windows.js, against doubles.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const { world, ICON_TOP, icon, window, logged } = d;

const CHROME_ICON = icon('Google Chrome', 848);
const CHROME_HIDDEN = icon('Google Chrome', 848, ICON_TOP.dockHidden);
const SLACK_ICON = icon('Slack', 913);
const ON_CHROME = { x: 880, y: 1040 };
const ON_SLACK = { x: 945, y: 1040 };
const IN_WINDOW = { x: 880, y: 500 };

function hover(selected, pointer) {
  Object.assign(world, { selected, pointer });
  world.watched.at(-1).fn();
}

function onChrome(setup) {
  d.load('dock_cycle.js', setup);
  hover(CHROME_ICON, ON_CHROME);
}

const tapRuns = () => world.taps[0].running;
const button = (type, flags = []) => d.event(type, { flags, location: world.pointer }).swallowed;

function click(flags) {
  assert(tapRuns(), 'a click with the tap stopped');
  const swallowed = ['leftMouseDown', 'leftMouseUp'].map((type) => button(type, flags));
  d.runTimers(0);
  return swallowed;
}

const taken = (flags) => assert.deepEqual(click(flags), [true, true]);
const leftAlone = (flags) => assert.deepEqual(click(flags), [false, false]);
const alertedOnce = (text) => {
  assert.equal(world.alerts.length, 1, world.alerts.join(' | '));
  assert(world.alerts[0].includes(text), world.alerts[0]);
};

test('the tap runs only while the pointer is on the front app icon', () => {
  d.load('dock_cycle.js');
  assert.deepEqual([world.watched[0].isList, world.watched[0].name], [true, 'AXSelectedChildrenChanged']);
  assert(!tapRuns());
  hover(SLACK_ICON, ON_SLACK);
  assert(!tapRuns());
  hover(CHROME_ICON, ON_CHROME);
  assert(tapRuns());
  hover(SLACK_ICON, ON_SLACK);
  assert(!tapRuns());
});

test('the pointer leaving upward stops the tap, though the Dock names the icon still', () => {
  onChrome();
  hover(CHROME_ICON, { x: 867, y: 981 });
  assert(!tapRuns());
});

test('the pointer read a point short of the icon side arms the tap', () => {
  d.load('dock_cycle.js');
  hover(CHROME_ICON, { x: 847.4, y: 1040 });
  assert(tapRuns());
});

test('an icon named while the Dock slides in arms the tap', () => {
  d.load('dock_cycle.js');
  hover(CHROME_HIDDEN, { x: 867, y: 1080 });
  assert(tapRuns());
});

test('a folder, the Trash, or an icon with no title or frame does not arm', () => {
  d.load('dock_cycle.js');
  for (const other of [
    icon('Google Chrome', 848, ICON_TOP.dockShown, 'AXFolderDockItem'),
    icon('Trash', 848, ICON_TOP.dockShown, 'AXTrashDockItem'),
    icon(null, 848),
    { ...CHROME_ICON, frame: null },
  ]) {
    hover(other, ON_CHROME);
    assert(!tapRuns(), JSON.stringify(other));
  }
  assert.deepEqual(world.alerts, []);
});

test('an app whose name starts with an invisible mark is matched', () => {
  d.load('dock_cycle.js', { front: d.app('net.whatsapp.WhatsApp', '\u200eWhatsApp') });
  hover(icon('WhatsApp', 848), ON_CHROME);
  assert(tapRuns());
});

test('another app coming to front under the pointer stops the tap', () => {
  onChrome();
  world.front = d.slack;
  world.onActivate(d.slack);
  assert(!tapRuns());
});

test('a Dock on a side of the screen is said', () => {
  onChrome({ orientation: 'AXVerticalOrientation' });
  assert(!tapRuns());
  alertedOnce('only one at the bottom is handled');
});

test('clicks walk the windows and go round', () => {
  onChrome();
  for (let i = 0; i < 5; i += 1) taken();
  assert.deepEqual(world.focused, [102, 103, 104, 101, 102]);
});

test('the order is the one at the first click, though each window is then used', () => {
  onChrome();
  taken();
  d.runTimers(2);
  taken();
  assert.deepEqual(world.focused, [102, 103]);
});

test('a walk left alone starts over from the order then', () => {
  onChrome();
  d.runTimers(2);
  taken();
  d.runTimers(2);
  world.now += 6;
  taken();
  assert.deepEqual(world.focused, [102, 101]);
});

test('the pointer leaving the icon ends the walk', () => {
  onChrome();
  d.runTimers(2);
  taken();
  d.runTimers(2);
  hover(CHROME_ICON, IN_WINDOW);
  hover(CHROME_ICON, ON_CHROME);
  taken();
  assert.deepEqual(world.focused, [102, 101]);
});

test('the Dock hiding under a pointer that stays put does not end the walk', () => {
  onChrome();
  taken();
  hover(CHROME_HIDDEN, ON_CHROME);
  leftAlone();
  assert(!tapRuns());
  hover(CHROME_ICON, ON_CHROME);
  taken();
  assert.deepEqual(world.focused, [102, 103]);
});

test('a click off the icon is left alone, and stops the tap', () => {
  for (const pointer of [IN_WINDOW, { x: 700, y: 1040 }]) {
    onChrome();
    world.pointer = pointer;
    leftAlone();
    assert(!tapRuns());
    assert(
      logged(
        `disarmed: click off the icon: pointer (${pointer.x}, ${pointer.y}), icon (848, ${ICON_TOP.dockShown}) 65 x 81`,
      ),
      world.logged.at(-1),
    );
  }
});

test('a click on an icon whose app has quit says the icon is gone', () => {
  d.load('dock_cycle.js');
  const quit = icon('Google Chrome', 848);
  hover(quit, ON_CHROME);
  quit.frame = null;
  leftAlone();
  assert(logged('disarmed: click off the icon: pointer (880, 1040), icon gone'));
});

test('a click below the icon, down to the edge of the screen, is on it', () => {
  onChrome();
  world.pointer = { x: 880, y: 1079.5 };
  taken();
});

test('a click with a modifier held is left to the Dock; caps lock is none', () => {
  onChrome();
  leftAlone(['ctrl', 'leftCtrl']);
  taken(['capslock']);
});

test('an app with one window keeps the click of the Dock', () => {
  onChrome({ windows: [window(101), window(201, { application: d.slack })] });
  leftAlone();
  assert.deepEqual([world.focused, world.alerts], [[], []]);
});

test('a minimized window is not walked to', () => {
  onChrome({ windows: [window(101), window(102, { isMinimized: true }), window(103)] });
  taken();
  taken();
  assert.deepEqual(world.focused, [103, 101]);
});

test('a list that throws is alerted, and the click left to the Dock', () => {
  onChrome();
  Object.defineProperty(world.windows[0], 'title', {
    get: () => {
      throw new Error('no list');
    },
  });
  leftAlone();
  alertedOnce('no list');
});

test('a click made while a window comes forward, which then fails, is swallowed whole', () => {
  onChrome();
  let down;
  Object.assign(world, {
    focusFails: true,
    duringFocus: () => {
      down = button('leftMouseDown');
    },
  });
  taken();
  assert(down);
  assert(button('leftMouseUp'));
  alertedOnce('did not bring window 102 forward');
});

test('with no window current the first click goes to the most recent window', () => {
  onChrome();
  d.focusEvents(null);
  taken();
  taken();
  assert.deepEqual(world.focused, [101, 102]);
});

test('a window closed since the first click is alerted, and the next click starts over', () => {
  onChrome();
  taken();
  world.windows.find((win) => win.id === 103).role = null;
  world.windows = world.windows.filter((win) => win.id !== 103);
  taken();
  alertedOnce('window 103 has closed');
  taken();
  assert.deepEqual(world.focused, [102, 101]);
});

test('a restarted Dock is watched from the next app switch', () => {
  d.load('dock_cycle.js');
  world.dockPid = null;
  world.onActivate(d.chrome);
  assert.deepEqual([world.watched.length, world.alerts.length], [1, 0]);
  world.dockPid = 78;
  world.onActivate(d.chrome);
  assert.deepEqual([world.watched.length, world.watched[1].pid], [2, 78]);
});

test('no Dock at load, or one with no list of icons, is said', () => {
  assert.throws(() => d.load('dock_cycle.js', { dockPid: null }), /the Dock is not running/);
  assert.throws(() => d.load('dock_cycle.js', { noList: true }), /shows no list of icons/);
  alertedOnce('shows no list of icons');
});

test('app switches away from the Dock do not ask it anything', () => {
  d.load('dock_cycle.js');
  world.selectedReads = 0;
  world.onActivate(d.slack);
  assert.equal(world.selectedReads, 0);
});

test('arming and clicks are logged', () => {
  onChrome();
  taken();
  hover(CHROME_ICON, IN_WINDOW);
  for (const text of [
    'watching the Dock (pid 77)',
    "armed: pointer on Google Chrome's icon",
    'walk: 4 windows of com.google.Chrome',
    'click: window 2 of 4, id 102',
    'disarmed: pointer off the icon',
    'walk over: pointer left the icon',
  ]) {
    assert(logged(text), `not logged: ${text}`);
  }
});

finish();
