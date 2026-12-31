// Hammerspoon 2's panel.js and glass.js, through picker.js: a panel's life from its
// opening to the keyboard given back.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { page } = ui;
const { parked } = page;
const { world } = d;

const ROWS = [
  { id: 'a', title: 'one', detail: '1' },
  { id: 'b', title: 'two', detail: '2' },
];
const DRAW_SECONDS = 1;
const BLANK_SECONDS = 0.3;
let picked;
let cancels;

function setUp({ open = true, onPick = (id) => picked.push(id), ...world } = {}) {
  picked = [];
  cancels = 0;
  const picker = ui.load('picker.js', world);
  const ask = picker.create({
    onPick,
    onCancel: () => {
      cancels += 1;
    },
  });
  page.loaded();
  if (open) ask.show(ROWS);
  return ask;
}
const send = (message) => world.page.messages.picker(message);
const lastGlass = () => world.glass.at(-1)?.cmd;

test('it opens in place, the glass seen with its page, and takes the keyboard a frame later', () => {
  setUp();
  assert(!parked());
  assert.deepEqual(page.data().rows, ROWS);
  const { x, y, w, h } = world.page.frame;
  assert(world.page.evals.at(-1).body.includes(`drawPanel(1, ${w}, ${h}, `));
  page.answer(2);
  assert.deepEqual(world.glass, [{ cmd: 'place', x, y, w, h, radius: world.glass[0].radius }]);
  page.painted();
  assert.equal(lastGlass(), 'show');
  assert.deepEqual(world.activated, []);
  world.page.messages.panel({ action: 'drawn', opening: 1 });
  assert.deepEqual(world.activated, ['self']);
  assert(!world.timers.some(({ seconds }) => seconds === DRAW_SECONDS));
});

test('it is in the middle of the screen of the focused window', () => {
  setUp();
  const { x, y, w, h } = world.page.frame;
  const { frame } = ui.SCREEN;
  assert(Math.abs(x + w / 2 - (frame.x + frame.w / 2)) <= 1);
  assert(Math.abs(y + h / 2 - (frame.y + frame.h / 2)) <= 1);
});

test('a pick gives the keyboard back, and is no cancel', () => {
  setUp();
  page.drawn();
  send({ action: 'pick', id: 'b' });
  assert.deepEqual(picked, ['b']);
  assert.deepEqual(world.activated, ['self', d.chrome.bundleID]);
  assert.equal(cancels, 0);
});

test('so does a pick that fails, which is alerted', () => {
  setUp({
    onPick() {
      throw new Error('window gone');
    },
  });
  page.drawn();
  send({ action: 'pick', id: 'b' });
  assert.deepEqual(world.activated, ['self', d.chrome.bundleID]);
  assert.match(world.alerts[0], /window gone/);
});

test('Esc gives the keyboard back to the app before', () => {
  setUp();
  page.drawn();
  send({ action: 'cancel' });
  assert.deepEqual(world.activated, ['self', d.chrome.bundleID]);
  assert.equal(cancels, 1);
});

test('the window is parked once its page is blank, or after a moment without word of it', () => {
  setUp();
  page.drawn();
  send({ action: 'cancel' });
  assert(!parked());
  assert.match(world.page.scripts.at(-1), /blankPanel/);
  page.blanked();
  assert(parked());

  setUp();
  send({ action: 'cancel' });
  d.runTimers(BLANK_SECONDS);
  assert(parked());
});

test('it is parked from the start, on the outermost screen, and again when the screens change', () => {
  setUp({ open: false });
  assert(parked());
  world.screens = [ui.SCREEN, { fullFrame: { x: 1920, y: -200, w: 1000, h: 800 } }];
  d.tell('change');
  assert.deepEqual([world.page.frame.x, world.page.frame.y], [2919, 599]);
  world.screens = [];
  d.tell('change');
  assert.equal(world.alerts.length, 0);
});

test('a change of screens leaves one that is up where it is', () => {
  setUp();
  d.tell('change');
  assert(!parked());
});

test('the glass goes with the page, not before it', () => {
  setUp();
  page.drawn();
  send({ action: 'cancel' });
  assert.equal(lastGlass(), 'show');
  page.blank();
  assert.equal(lastGlass(), 'hide');

  setUp();
  page.drawn();
  send({ action: 'cancel' });
  d.runTimers(BLANK_SECONDS);
  assert.equal(lastGlass(), 'hide');
});

test('opened again while going, it stays', () => {
  const ask = setUp();
  page.drawn();
  send({ action: 'cancel' });
  ask.show(ROWS);
  page.blank(1);
  page.blanked(1);
  d.runTimers(BLANK_SECONDS);
  assert.equal(lastGlass(), 'place');
  page.drawn();
  assert.equal(lastGlass(), 'show');
  assert(!parked());
});

test('another app coming forward, or the page losing the keyboard, closes it for good', () => {
  for (const lose of [
    () => d.tell('didActivate', { pid: 33, bundleID: 'com.apple.finder' }),
    () => world.page.messages.panel({ action: 'blur' }),
  ]) {
    setUp();
    page.drawn();
    lose();
    assert.equal(cancels, 1);
    assert.deepEqual(world.activated, ['self']);
    lose();
    assert.equal(cancels, 1);
  }
});

test('another panel takes its place: glass, page, and the app the keyboard goes back to', () => {
  setUp();
  page.drawn();
  const under = world.page;
  world.front = { pid: 1, bundleID: d.SELF };
  const over = require(`${d.config}/picker.js`).create({ onPick() {}, onCancel() {} });
  page.loaded();
  over.show(ROWS);
  assert.equal(cancels, 1);
  page.drawn();
  under.messages.panel({ action: 'blank', opening: 1 });
  d.runTimers(BLANK_SECONDS);
  assert.deepEqual([parked(under), parked(), lastGlass()], [true, false, 'show']);
  send({ action: 'cancel' });
  assert.deepEqual(world.activated, ['self', 'self', d.chrome.bundleID]);
  assert.equal(cancels, 1);
});

test("Hammerspoon's own coming forward leaves it up", () => {
  setUp();
  d.tell('didActivate', { pid: 1, bundleID: d.SELF });
  assert.equal(cancels, 0);
});

test('a page that never draws is closed, alerted, and the keyboard given back', () => {
  setUp();
  d.runTimers(DRAW_SECONDS);
  assert.deepEqual(world.activated, [d.chrome.bundleID]);
  assert.equal(cancels, 1);
  assert.match(world.alerts[0], /did not draw/);
});

test("an earlier opening's painted shows no glass for this one, nor one after closing", () => {
  const ask = setUp();
  ask.show(ROWS);
  page.painted(1);
  send({ action: 'cancel' });
  page.painted(2);
  assert(!world.glass.some(({ cmd }) => cmd === 'show'));
});

test('a click as it closes is dropped, a message not known alerted', () => {
  setUp();
  send({ action: 'cancel' });
  send({ action: 'pick', id: 'a' });
  assert.deepEqual(picked, []);
  send({ action: 'explode' });
  assert.match(world.alerts[0], /not known here/);
});

test('rows the page did not draw are alerted', () => {
  setUp();
  page.answer(1);
  assert.match(world.alerts[0], /rendered 1 rows of 2/);
});

test('before its page has loaded an opening says to try again', () => {
  const ask = ui.load('picker.js').create({ onPick() {}, onCancel() {} });
  assert.throws(() => ask.show(ROWS), /still loading/);
});

test('a reload with it up gives the keyboard back', () => {
  setUp();
  page.drawn();
  hs.onShutdown();
  assert.deepEqual(world.activated, ['self', d.chrome.bundleID]);
});

test('the glass helper is started again by the next opening after it ended', () => {
  const ask = setUp();
  send({ action: 'cancel' });
  world.helpers[0].ended(1);
  assert.match(world.alerts[0], /glass helper ended \(1\)/);
  ask.show(ROWS);
  page.drawn();
  assert.equal(world.helpers.length, 2);
  assert.equal(lastGlass(), 'show');
});

test('a page has its styles and scripts put in place of their tags, and no others', () => {
  setUp({ open: false });
  const panel = require(`${d.config}/panel.js`);
  const log = () => {};
  const failure = require(`${d.config}/failure.js`).create('test', log);
  panel.create({ name: 'hud', page: 'hud.html', radius: 1, log, failure, handlers: {} });
  assert(!/<link|<script src/.test(world.page.html));
  assert.match(world.page.html, /contextmenu/);
  assert.match(world.page.html, /function clockParts\(/);
  assert.equal(world.page.html.match(/-->/g).length, 1);
  const { read } = hs.fs;
  hs.fs.read = (file) => read(file).replace('<script src="hud_page.js">', '<script defer src="hud_page.js">');
  assert.throws(
    () => panel.create({ name: 'hud', page: 'hud.html', radius: 1, log, failure, handlers: {} }),
    /cannot load/,
  );
});

finish();
