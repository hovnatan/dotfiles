// Hammerspoon 2's eye_breaks.js over doubles: its senses, the menu bar, the edge tab, the
// break screen, and what it keeps; with eye_breaks_draw.js, display_wake.js and pushover.js.
// The timing itself is hs2_eye_breaks_core_test.js.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { world } = d;

const TICK = 30;
const FAST = 1;
const MIN = 60;
const START = 1800000000;
const SAVED = 'eye_breaks.state';
const PUSHOVER = {
  [`${d.HOME}/.config/pushover/user`]: 'user-key\n',
  [`${d.HOME}/.config/pushover/token`]: 'token-key\n',
};
const VIDEO = { type: 'NoDisplaySleepAssertion', name: 'Video Wake Lock', pid: 23 };

const rested = (ago) => ({ lastRestAt: START - ago, lastLongRestAt: START - ago, lastTickAt: START, edgeTab: true });

// Loaded with the last rest `ago` seconds back.
const load = (ago = 0, setup = {}) =>
  ui.load('eye_breaks.js', {
    now: START,
    apps: { 23: d.chrome },
    saved: { [SAVED]: JSON.stringify({ ...rested(ago), ...setup.state }) },
    ...setup,
  });
const menu = () => world.menus.eye_breaks;
const up = () => world.canvases.filter((one) => one.shown && !one.destroyed && one.set.level[0] !== 'screenSaver');
const screens = () =>
  world.canvases.filter((one) => one.shown && !one.destroyed && one.onMouse && one.set.level[0] === 'screenSaver');
const texts = (canvas) => canvas.elements.filter(({ type }) => type === 'text').map(({ text }) => text);
const pillText = () => menu().set.setIcon[0]?.elements[1].text ?? null;
const click = (canvas, message, id) => canvas.onMouse(canvas, message, id, 5, 5);

async function main() {
  await test('nothing due: the menu bar counts down in plain text, no edge tab', () => {
    load(5 * MIN);
    assert.deepEqual([menu().title, pillText(), up().length], ['15m', null, 0]);
    assert(world.timers.some(({ seconds, repeats }) => seconds === TICK && repeats));
  });

  await test('due: a pill and the edge tab, red for a short break, purple for a long one', () => {
    load(25 * MIN);
    assert.deepEqual([menu().title, pillText()], [null, '+5m']);
    const [red] = up();
    assert(texts(red).includes('+5m'));
    assert.equal(red.frame.x + red.frame.w, 1920);
    load(80 * MIN);
    const [purple] = up();
    assert(texts(purple).includes('+5m'));
    assert.notDeepEqual(purple.elements[0].fillColor, red.elements[0].fillColor);
  });

  await test('the edge tab grows with the minutes, to a third of the screen', () => {
    const height = (ago) => {
      load(ago);
      return up()[0].frame.h;
    };
    const [soon, later, longest, longer] = [20, 30, 74, 74 + 75 * 4].map((minutes) => height(minutes * MIN));
    assert(soon < later && later < longest);
    assert(longer <= Math.floor(ui.SCREEN.frame.h / 3));
  });

  await test('minutes without input stand under the number', () => {
    load(25 * MIN, { idle: 3 * MIN });
    assert(texts(up()[0]).includes('3m'));
  });

  await test('a click takes the due break, a right or Control-click snoozes it', () => {
    load(25 * MIN);
    assert.deepEqual(up()[0].set.clickActivating, [false]);
    click(up()[0], 'rightMouseDown');
    assert.equal(up().length, 0);
    assert.equal(menu().title, '10m');
    load(25 * MIN);
    click(up()[0], 'mouseDown');
    assert.equal(up().length, 0);
    assert.equal(screens().length, 1);
    assert.equal(menu().title, 'break');
  });

  await test('the break screen is on every screen, counts by the second, and ends in rest', () => {
    const second = { ...ui.SCREEN, fullFrame: { x: 1920, y: 0, w: 1000, h: 800 } };
    const eye = load(25 * MIN, { screens: [ui.SCREEN, second] });
    eye.dueBreakNow();
    assert.equal(screens().length, 2);
    assert(texts(screens()[1]).includes('30'));
    assert(world.timers.some(({ seconds, repeats }) => seconds === FAST && repeats));
    world.now += 13;
    d.runTimers(FAST);
    assert(texts(screens()[0]).includes('17'));
    world.now += 17;
    d.runTimers(FAST);
    assert.equal(screens().length, 0);
    assert.equal(menu().title, '20m');
    assert(!Object.hasOwn(world.hotkeys, 'escape'));
  });

  await test('Esc and the buttons: close keeps the break due, cancel gives it up, lock locks', () => {
    const eye = load(25 * MIN);
    eye.dueBreakNow();
    world.hotkeys.escape.pressed();
    assert.deepEqual([screens().length, up().length], [0, 1]);
    eye.dueBreakNow();
    click(screens()[0], 'mouseDown', 'lock');
    assert.equal(world.lockAsks, 1);
    assert.equal(screens().length, 1);
    click(screens()[0], 'mouseUp', 'cancel');
    click(screens()[0], 'mouseDown', 'cancel');
    assert.deepEqual([screens().length, up().length, menu().title], [0, 0, '20m']);
  });

  await test('Option-9 starts the due break, and not again under one', () => {
    load(80 * MIN);
    world.hotkeys['alt+9'].pressed();
    assert(texts(screens()[0]).includes('10:00'));
    const [screen] = screens();
    world.now += 5;
    world.hotkeys['alt+9'].pressed();
    assert.equal(screens()[0], screen);
    assert(texts(screen).includes('10:00'));
  });

  await test('the menu says when each break is due and offers the choices', () => {
    load(25 * MIN);
    const items = menu().set.setMenu[0]();
    const titles = items.map(({ title }) => title);
    assert.equal(titles[0], '30s break: 5m overdue (last rest 25m ago)');
    assert.equal(titles[1], '10m break: due in 50m (last 10m rest 25m ago)');
    items.find(({ title }) => title === 'Show Edge Tab').fn();
    assert.equal(up().length, 0);
    const again = menu().set.setMenu[0]();
    assert.equal(again.find(({ title }) => title === 'Show Edge Tab').checked, false);
    again.find(({ title }) => title.startsWith('Take a 10m')).fn();
    assert(texts(screens()[0]).includes('Long break'));
  });

  await test('a video hides the edge tab; WhatsApp and a command line do not', () => {
    const edgeTabOver = (assertions, apps = {}) => {
      load(25 * MIN, { assertions, apps: { 23: d.chrome, ...apps }, state: {} });
      return up().length;
    };
    const wake = 'PreventUserIdleDisplaySleep';
    assert.equal(edgeTabOver([]), 1);
    load(25 * MIN, { assertions: [VIDEO] });
    assert(
      menu()
        .set.setMenu[0]()
        .some(({ title }) => title.startsWith('Edge tab hidden: Google Chrome')),
    );
    const whatsapp = d.app('net.whatsapp.WhatsApp', 'WhatsApp');
    edgeTabOver([{ type: wake, name: 'x', pid: 40 }], { 40: whatsapp });
    assert(
      !menu()
        .set.setMenu[0]()
        .some(({ title }) => title.startsWith('Edge tab hidden')),
    );
    edgeTabOver([{ type: wake, name: 'caffeinate command-line tool', pid: 41 }]);
    assert(
      !menu()
        .set.setMenu[0]()
        .some(({ title }) => title.startsWith('Edge tab hidden')),
    );
    edgeTabOver([{ type: 'PreventUserIdleSystemSleep', name: 'Playing audio', pid: 23 }]);
    assert(
      !menu()
        .set.setMenu[0]()
        .some(({ title }) => title.startsWith('Edge tab hidden')),
    );
  });

  await test('of several holding the display awake the answer is always the same one', () => {
    ui.load('eye_breaks.js', { now: START, apps: { 23: d.chrome, 50: d.app('us.zoom.xos', 'zoom.us') } });
    const wake = require(`${d.config}/display_wake.js`);
    const zoom = { type: 'PreventUserIdleDisplaySleep', name: 'Zoom meeting', pid: 50 };
    for (const assertions of [
      [zoom, VIDEO],
      [VIDEO, zoom],
    ]) {
      world.assertions = assertions;
      assert.deepEqual(wake.watching(), { app: 'Google Chrome', kind: VIDEO.type, name: VIDEO.name });
    }
  });

  await test('a lock of a while is rest; back after a long one a sound says so', () => {
    load(25 * MIN);
    d.tell('screensDidLock');
    world.now += 40;
    d.tell('screensDidUnlock');
    assert.equal(menu().title, '20m');
    assert.deepEqual(world.sounds, []);
    d.tell('screensDidLock');
    world.now += 6 * MIN;
    d.tell('screensDidUnlock');
    assert.deepEqual(world.sounds, ['Glass']);
  });

  const breakUnderLock = async (setup) => {
    const eye = load(25 * MIN, setup);
    eye.dueBreakNow();
    d.tell('screensDidLock');
    world.now += 31;
    d.runTimers(FAST);
    await d.settled();
  };

  await test('a break that ends under the lock is told to the phone, its keys never logged', async () => {
    await breakUnderLock({ files: { ...PUSHOVER } });
    assert.deepEqual(world.posts[0].body, {
      user: 'user-key',
      token: 'token-key',
      title: 'Eye break over',
      message: 'The 30s break has ended.',
    });
    assert(d.logged('phone: sent'));

    await breakUnderLock({ files: { ...PUSHOVER }, answer: { status: 400, body: 'bad token-key for user-key' } });
    assert(d.logged('phone: NOT told, Pushover answered 400: bad <token> for <user>'));
    assert(!world.logged.some((line) => line.includes('token-key')));
    assert.deepEqual(world.alerts, []);
  });

  await test('with no phone set up that is only logged, with half of it an error', async () => {
    await breakUnderLock();
    assert(world.logged.some((line) => line.includes('no pushover config')));
    const [user] = Object.keys(PUSHOVER);
    await breakUnderLock({ files: { [user]: 'user-key' } });
    assert(world.logged.some((line) => line.includes('token is missing')));
    assert.equal(world.posts.length, 0);
  });

  await test('what the clocks say is kept, and written when it changes', () => {
    const eye = load(25 * MIN);
    const savedNow = () => JSON.parse(world.saved[SAVED]);
    const before = world.saved[SAVED];
    world.now += 5;
    d.tell('screensDidLock');
    assert.equal(world.saved[SAVED], before);
    d.tell('screensDidUnlock');
    eye.choose('snooze');
    assert.equal(savedNow().snoozedUntil, world.now + 10 * MIN);
  });

  await test('saved state that does not fit is alerted, with how to clear it', () => {
    assert.throws(() => load(0, { state: { edgeTab: 'yes' } }), /hs\.userdefaults\.clear\("eye_breaks\.state"\)/);
  });

  await test('an error in a tick stops it where a frozen clock would look alive', () => {
    const eye = load(25 * MIN);
    eye.dueBreakNow();
    world.idle = null;
    d.runTimers(FAST);
    assert.deepEqual([screens().length, up().length, menu().title], [0, 0, 'breaks: error']);
    assert.equal(world.alerts.length, 1);
    assert.equal(eye.status().stopped, true);
    eye.dueBreakNow();
    assert.equal(screens().filter((one) => texts(one).includes('Look away')).length, 0);
  });

  await test("the HUD's status names the due break's tone and has its rows, which choose() runs", () => {
    const eye = load(80 * MIN);
    const status = eye.status();
    assert.deepEqual([status.due, status.dueTone, status.title], ['long', 'purple', '+5m']);
    assert.deepEqual(
      status.rows.map(({ id }) => id),
      ['due', 'short', 'long', 'snooze', 'long_snooze', 'cancel'],
    );
    const [due, short] = status.rows;
    assert.deepEqual([due.title, due.detail, due.badge], ['Start Due Long Break', '10m · 5m overdue', '⌥9']);
    assert.deepEqual([short.title, short.detail], ['Take a Short Break Now', '30s · 1h00m overdue']);
    assert.throws(() => eye.choose('nap'), /no such choice: nap/);
    eye.choose('due');
    assert(texts(screens()[0]).includes('Long break'));

    const rested = load(0).status().rows;
    assert.equal(rested[0].id, 'short');
    assert(rested.find(({ id }) => id === 'snooze').disabled);
  });

  finish();
}

void main();
