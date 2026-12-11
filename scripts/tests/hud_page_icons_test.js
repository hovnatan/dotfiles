// Unit tests for the icons home/.hammerspoon/hud.js draws: a Row's app icon
// and Emblem, a Tile's icon or symbol, and icons that arrive late.
// Runs under Node 24 from scripts/tests/hud_test.sh.
const assert = require('node:assert/strict');
const { makeEnv, samplePayload, lit, test, finish } = require('./hud_page_harness.js');

test('setIcons swaps the native icon in for the fallback one, keeping selection and scroll', () => {
  const { hud, ids } = makeEnv();
  const body = ids['pane-body'];
  const payload = samplePayload({ icons: { 'fallback:gh': 'fallback' } });
  Object.assign(payload.panes.all_windows.rows[0], { icon: 'dark:gh', fallbackIcon: 'fallback:gh' });
  hud.render(payload);
  body.scrollTop = 42;
  hud.moveSelection(1);
  const row = (i) => body.querySelectorAll('.row')[i];
  const icons = () => row(0).querySelectorAll('.row-icon');
  const shape = () => icons().map((i) => `${[...i.classList.set].join(' ')}=${i.src}`);
  assert.deepEqual(shape(), ['row-icon=fallback'], 'before');
  hud.setIcons({ 'dark:gh': 'native-dark' });
  assert.deepEqual(shape(), ['row-icon=native-dark'], 'after');
  assert.equal(body.scrollTop, 42, 'scroll kept');
  assert(row(2).classList.contains('selected'), 'selection kept');
});

test("a Row's Emblem sits in its icon's slot: the first letter of its text, in the colors it names", () => {
  const { hud, ids } = makeEnv();
  const payload = samplePayload();
  payload.panes.all_windows.rows[3].emblem = { text: 'Ünal', color: '#636366', ink: '#ffffff' };
  hud.render(payload);
  const slots = ids['pane-body'].querySelectorAll('.row').map((row) => row.children[0]);
  assert(
    slots.every((slot) => slot.classList.contains('row-icon-slot')),
    'every Row keeps the slot, so titles line up',
  );
  const emblems = slots.map((slot) =>
    slot.querySelectorAll('.row-emblem').map((e) => [e.textContent, e.style.background, e.style.color]),
  );
  assert.deepEqual(emblems, [[], [['w', '#0b57d0', '#ffffff']], [], [['Ü', '#636366', '#ffffff']]]);
});

test("a Tile shows its app's icon, or its symbol as a mask; setIcons brings a late icon in", () => {
  const { hud, ids } = makeEnv();
  const payload = samplePayload({ icons: { 'symbol:eye': 'eye-png', 'symbol:macwindow': 'window-png' } });
  Object.assign(payload.rail[0], { icon: 'dark:gh', symbol: 'symbol:macwindow' });
  payload.rail[2].symbol = 'symbol:eye';
  hud.render(payload);
  const icon = (i) => ids.rail.children[i].children[0];
  const shape = (i) => [[...icon(i).classList.set].join(' '), icon(i).src, icon(i).style.webkitMaskImage];
  assert.deepEqual(shape(2), ['tile-icon symbol', undefined, 'url(eye-png)']);
  assert.deepEqual(shape(0), ['tile-icon symbol', undefined, 'url(window-png)'], 'no app icon yet');
  const litBefore = lit(ids);
  hud.setIcons({ 'dark:gh': 'native-dark' });
  assert.deepEqual(shape(0), ['tile-icon', 'native-dark', undefined]);
  assert.deepEqual([lit(ids), litBefore.length], [litBefore, 1], 'the active Tile stays lit');
});

test('a Row draws its trailing status symbol as a mask with its tone, and omits it when absent', () => {
  const { hud, ids } = makeEnv();
  const payload = samplePayload({
    icons: {
      'row-symbol:bell.fill': 'bell-png',
      'row-symbol:speaker.wave.2.fill': 'speaker-png',
      'row-symbol:video.fill': 'video-png',
    },
  });
  payload.panes.all_windows.rows[0].status = { symbol: 'row-symbol:bell.fill', tone: 'amber', text: 'bell' };
  payload.panes.all_windows.rows[1].status = { symbol: 'row-symbol:video.fill', tone: 'red', text: 'recording' };
  payload.panes.all_windows.rows[2].status = { symbol: 'row-symbol:speaker.wave.2.fill', text: 'audio' };
  hud.render(payload);
  const statuses = ids['pane-body']
    .querySelectorAll('.row')
    .map((row) =>
      row.querySelectorAll('.row-status').map((el) => [[...el.classList.set].join(' '), el.style.webkitMaskImage]),
    );
  assert.deepEqual(statuses, [
    [['row-status amber symbol', 'url(bell-png)']],
    [['row-status red symbol', 'url(video-png)']],
    [['row-status symbol', 'url(speaker-png)']],
    [],
  ]);
});

finish();
