// Unit tests for home/.hammerspoon/hud.js (Search filtering, Switch-to-Search
// handoff, bare s in normal HUD mode, keyboard and mouse behavior).
// Runs under Node 24 from scripts/tests/hud_test.sh.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repo = process.argv[2];
const logPath = process.argv[3];
assert(repo, 'pass the repo path');
assert(logPath, 'pass the event log path');

const { filterRows, initHud } = require(path.join(repo, 'home/.hammerspoon/hud.js'));
const { FakeElement } = require('./hud_page_doubles.js');

let scenario = 'setup';
function note(msg) {
  const line = `${new Date().toISOString().replace(/\.\d{3}Z$/, 'Z')} [${scenario}] ${msg}\n`;
  fs.appendFileSync(logPath, line);
  process.stdout.write(line);
}

function makeEnv() {
  const ids = Object.fromEntries(
    ['shell', 'rail', 'pane', 'pane-title', 'pane-search', 'pane-hint', 'pane-body', 'pane-footer'].map((id) => [
      id,
      new FakeElement(),
    ]),
  );
  const doc = Object.assign(new FakeElement(), {
    documentElement: new FakeElement(),
    getElementById: (id) => ids[id],
    createElement: () => new FakeElement(),
  });
  const messages = [];
  const rafQueue = [];
  const win = {
    webkit: { messageHandlers: { hud: { postMessage: (m) => messages.push(m) } } },
    requestAnimationFrame: (cb) => rafQueue.push(cb),
  };
  const hud = initHud(doc, win);
  return { hud, doc, ids, messages, rafQueue };
}

function samplePayload(extra = {}) {
  return {
    colors: { fg: '#fff', mark: '#fc0' },
    sizes: { row: 48 },
    rail: [
      { id: 'app_windows', pane: 'app_windows', key: 'w', title: 'App windows', sub: 'Ghostty' },
      { id: 'all_windows', pane: 'all_windows', key: 'a', title: 'All Windows' },
      { id: 'eye_breaks', pane: 'eye_breaks', key: 'b', title: 'Eye Break' },
      { id: 'mic_mute', actionId: 'mic_mute', key: 'm', title: 'Microphone' },
      { id: 'shortcuts', pane: 'shortcuts', key: '/', title: 'Shortcuts' },
    ],
    panes: {
      app_windows: {
        kind: 'list',
        title: 'Ghostty Windows',
        hint: '2 windows',
        empty: 'No windows for Ghostty',
        selected: 1,
        rows: [
          {
            id: '101',
            title: '[vm/api]',
            detail: '',
            tags: [{ text: 'mbp' }],
            app: 'Ghostty',
          },
          { id: '102', title: '~/.dotfiles', detail: '', app: 'Ghostty' },
        ],
      },
      all_windows: {
        kind: 'list',
        title: 'All Windows',
        hint: '4 recent',
        empty: 'No windows listed by windowd',
        selected: 1,
        rows: [
          {
            id: '101',
            title: '[vm/api]',
            detail: '',
            tags: [{ text: 'mbp' }],
            app: 'Ghostty',
          },
          {
            id: '201',
            title: 'Meet - standup',
            detail: '',
            tags: [{ text: 'gsuite' }, { text: 'work' }],
            app: 'Google Chrome',
          },
          { id: '102', title: '~/.dotfiles', detail: 'minimized', tags: [{ text: 'mbp' }], app: 'Ghostty' },
          { id: '301', title: 'general', detail: '', app: 'Slack' },
        ],
      },
      eye_breaks: {
        kind: 'list',
        title: 'Eye Break',
        hint: '12m',
        footer: 'Last idle: 7m (12:05-12:12)',
        selected: 0,
        rows: [
          { id: 'short', title: 'Take a Short Break Now', detail: '30s · due in 12m' },
          { id: 'snooze', title: 'Snooze 10m', detail: '', disabled: true },
          { id: 'long', title: 'Take a Long Break Now', detail: '10m · due in 50m' },
        ],
      },
      shortcuts: {
        kind: 'shortcuts',
        title: 'Hammerspoon Shortcuts',
        hint: '1 active',
        groups: [{ name: 'HUD', items: [{ keys: 'S', desc: 'Search active pane' }] }],
      },
    },
    activePane: 'all_windows',
    ...extra,
  };
}

// Indexes of the highlighted rail tiles.
function lit(ids) {
  return ids.rail.querySelectorAll('.tile').flatMap((t, i) => (t.classList.contains('active') ? [i] : []));
}

let failures = 0;
function test(name, fn) {
  scenario = name;
  try {
    fn();
    note('PASS');
  } catch (err) {
    failures += 1;
    note(`FAIL: ${err.stack || err}`);
  }
}

test('filterRows matches multi-token case-insensitive substrings across title, tag, app, detail in MRU order', () => {
  const rows = samplePayload().panes.all_windows.rows;
  assert.deepEqual(
    filterRows(rows, '').map((r) => r.id),
    ['101', '201', '102', '301'],
  );
  assert.deepEqual(
    filterRows(rows, '   ').map((r) => r.id),
    ['101', '201', '102', '301'],
  );
  assert.deepEqual(
    filterRows(rows, 'chrome').map((r) => r.id),
    ['201'],
  );
  assert.deepEqual(
    filterRows(rows, 'work meet').map((r) => r.id),
    ['201'],
  );
  assert.deepEqual(
    filterRows(rows, 'GHOSTTY').map((r) => r.id),
    ['101', '102'],
  );
  assert.deepEqual(
    filterRows(rows, 'mbp api').map((r) => r.id),
    ['101'],
  );
  assert.deepEqual(
    filterRows(rows, 'minimized').map((r) => r.id),
    ['102'],
  );
  assert.deepEqual(
    filterRows(rows, 'gsuite').map((r) => r.id),
    ['201'],
  );
  assert.deepEqual(filterRows(rows, 'ghostty chrome'), []);
});

test('a Row separates tags and detail with bullets in .row-meta', () => {
  const { hud, ids } = makeEnv();
  hud.render(samplePayload());
  const rows = ids['pane-body'].querySelectorAll('.row');

  const metaItems = rows.map((row) => {
    const meta = row.querySelectorAll('.row-meta')[0];
    return meta ? meta.children.map((el) => el.textContent) : [];
  });
  assert.deepEqual(metaItems, [['mbp'], ['gsuite', '·', 'work'], ['mbp', '·', 'minimized'], []]);

  const tags = rows.map((row) => row.querySelectorAll('.row-tag'));
  assert.deepEqual([...tags[1][0].classList.set], ['row-tag']);
  assert.deepEqual([...tags[1][1].classList.set], ['row-tag']);
  assert.equal(tags[0][0].style.width, undefined, 'tags size to their own text');
  assert.equal(tags[1][0].style.width, undefined);
});

test('Switch header shows s search hint, and startSearch hands off while preserving selection', () => {
  const { hud, ids, doc, messages } = makeEnv();
  hud.render(samplePayload({ switchMode: '⌘⇥' }));
  assert.equal(ids.shell.classList.contains('switching'), true);
  assert.equal(ids['pane-hint'].textContent, '⌘⇥ · s search · release ⌘');

  // Row index 1 (id 201) is initially selected; step to row index 2 (id 102).
  hud.moveSelection(1);
  hud.startSearch();

  assert.equal(ids.shell.classList.contains('switching'), false);
  assert.equal(ids.shell.classList.contains('searching'), true);
  assert.equal(ids['pane-search'].focused, true);
  assert.equal(ids['pane-search'].placeholder, 'Search All Windows…');
  assert.equal(ids['pane-hint'].textContent, '4 / 4');

  // Enter immediately (empty query) picks the preserved selection (id 102).
  assert.equal(doc.dispatch('keydown', { key: 'Enter' }), true);
  assert.deepEqual(messages, [{ action: 'pick', pane: 'all_windows', id: '102' }]);
});

test('startSearch straight after render opens in Search, focused before whenPainted', () => {
  const { hud, ids, rafQueue, messages } = makeEnv();
  hud.render(samplePayload({ switchMode: '⌘⇥' }));
  hud.startSearch();
  assert.equal(ids.shell.classList.contains('searching'), true);
  assert.equal(ids.shell.classList.contains('switching'), false);
  assert.equal(ids['pane-hint'].textContent, '4 / 4');
  assert.equal(ids['pane-search'].focused, true);

  hud.whenPainted(1);
  while (rafQueue.length > 0) rafQueue.shift()();
  assert.deepEqual(messages, [{ action: 'painted', opening: 1 }]);
});

test('typing filters rows live, selects first match, handles navigation/Enter/Esc and no-matches', () => {
  const { hud, ids, doc, messages } = makeEnv();
  hud.render(samplePayload());
  hud.startSearch();

  // Typing "gh" matches Ghostty windows 101 and 102 in MRU order and selects index 0 (101).
  ids['pane-search'].value = 'gh';
  ids['pane-search'].dispatch('input');
  assert.equal(ids['pane-hint'].textContent, '2 / 4');
  assert.equal(ids['pane-body'].querySelectorAll('.row').length, 2);

  // Regular letters, digits, and left/right arrows are not swallowed by document keydown.
  for (const key of ['j', 'k', 'h', 'l', 'q', '1', 'a', 'w', ' ', 'ArrowLeft', 'ArrowRight']) {
    assert.equal(doc.dispatch('keydown', { key }), false, `${key} should go to input`);
  }

  // ArrowDown / Ctrl+N / Tab move selection among filtered rows.
  assert.equal(doc.dispatch('keydown', { key: 'ArrowDown' }), true);
  assert.equal(doc.dispatch('keydown', { key: 'Enter' }), true);
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'all_windows', id: '102' });

  assert.equal(doc.dispatch('keydown', { key: 'p', ctrlKey: true }), true);
  assert.equal(doc.dispatch('keydown', { key: 'Enter' }), true);
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'all_windows', id: '101' });

  assert.equal(doc.dispatch('keydown', { key: 'Tab' }), true);
  assert.equal(doc.dispatch('keydown', { key: 'Enter' }), true);
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'all_windows', id: '102' });

  // No matches: Enter is a no-op, empty message reads "No matches", Esc cancels.
  ids['pane-search'].value = 'zzzz';
  ids['pane-search'].dispatch('input');
  assert.equal(ids['pane-hint'].textContent, '0 / 4');
  assert.equal(ids['pane-body'].children[0].textContent, 'No matches');
  assert.equal(doc.dispatch('keydown', { key: 'Enter' }), true);
  assert.equal(messages.length, 0);

  assert.equal(doc.dispatch('keydown', { key: 'Escape' }), true);
  assert.deepEqual(messages.pop(), { action: 'cancel' });
});

test('Ctrl+M picks as Return does, in a list and in Search', () => {
  const { hud, doc, messages } = makeEnv();
  hud.render(samplePayload());
  assert.equal(doc.dispatch('keydown', { key: 'm', ctrlKey: true }), true);
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'all_windows', id: '201' });

  hud.render(samplePayload());
  hud.startSearch();
  assert.equal(doc.dispatch('keydown', { key: 'm', ctrlKey: true }), true);
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'all_windows', id: '201' });

  // Bare m is the mic tile's key, not a pick.
  hud.render(samplePayload());
  doc.dispatch('keydown', { key: 'm' });
  assert.deepEqual(messages.pop(), { action: 'run', id: 'mic_mute' });
});

test('bare s starts Search in normal HUD mode on list panes only, and re-render resets Search', () => {
  const { hud, ids, doc } = makeEnv();
  hud.render(samplePayload({ activePane: 'shortcuts' }));
  assert.equal(doc.dispatch('keydown', { key: 's' }), false, 's is a no-op on shortcuts pane');
  assert.equal(ids.shell.classList.contains('searching'), false);

  hud.render(samplePayload({ activePane: 'eye_breaks' }));
  assert.equal(ids['pane-hint'].textContent, '12m', 'normal header stays clean');
  assert.equal(ids['pane-footer'].textContent, 'Last idle: 7m (12:05-12:12)', 'eye_breaks footer shown');
  assert.equal(ids['pane-footer'].classList.contains('hidden'), false);
  assert.equal(doc.dispatch('keydown', { key: 's' }), true, 's prevented so it is not typed');
  assert.equal(ids.shell.classList.contains('searching'), true);
  assert.equal(ids['pane-search'].placeholder, 'Search Eye Break…');

  // Navigation skips disabled rows during Search.
  assert.equal(doc.dispatch('keydown', { key: 'ArrowDown' }), true);
  assert.equal(ids['pane-body'].querySelectorAll('.row')[2].classList.contains('selected'), true);

  // Re-rendering resets Search cleanly.
  hud.render(samplePayload({ activePane: 'all_windows' }));
  assert.equal(ids.shell.classList.contains('searching'), false);
  assert.equal(ids['pane-search'].value, '');
  assert.equal(ids['pane-hint'].textContent, '4 recent');
  assert.equal(ids['pane-footer'].textContent, '', 'pane without footer clears it');
  assert.equal(ids['pane-footer'].classList.contains('hidden'), true);
});

test('mouse behavior in Search: rail hover ignored, rail click exits Search, row hover/click works', () => {
  const { hud, ids, doc, messages } = makeEnv();
  hud.render(samplePayload());
  hud.startSearch();

  // Arm hover by moving > 4px.
  doc.dispatch('mousemove', { clientX: 0, clientY: 0 });
  doc.dispatch('mousemove', { clientX: 10, clientY: 0 });

  // Hovering a rail tile does NOT switch panes while searching.
  const tiles = ids.rail.querySelectorAll('.tile');
  tiles[0].dispatch('mousemove');
  assert.equal(ids['pane-title'].textContent, 'All Windows');
  assert.equal(ids.shell.classList.contains('searching'), true);

  // Mousedown outside input prevents focus steal; inside input does not.
  assert.equal(ids.shell.dispatch('mousedown', { target: ids['pane-body'] }), true);
  assert.equal(ids.shell.dispatch('mousedown', { target: ids['pane-search'] }), false);

  // Hovering and clicking a row selects/picks it.
  const rows = ids['pane-body'].querySelectorAll('.row');
  rows[3].dispatch('mousemove');
  assert.equal(rows[3].classList.contains('selected'), true);
  rows[3].dispatch('click');
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'all_windows', id: '301' });

  // Clicking a rail tile exits Search and picks that pane's own selected row, unfiltered.
  tiles[0].dispatch('click');
  assert.equal(ids.shell.classList.contains('searching'), false);
  assert.equal(ids['pane-title'].textContent, 'Ghostty Windows');
  assert.equal(ids['pane-hint'].textContent, '2 windows');
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'app_windows', id: '102' });
});

test('one rail tile is highlighted at most, whatever the pointer rests on', () => {
  const { hud, ids, doc } = makeEnv();
  // CSS :hover would light the tile under the pointer behind the page's back.
  const css = fs.readFileSync(path.join(repo, 'home/.hammerspoon/hud.css'), 'utf8');
  assert.doesNotMatch(css, /\.tile:hover/);

  hud.render(samplePayload({ activePane: 'shortcuts' }));
  const tiles = ids.rail.querySelectorAll('.tile');
  tiles[2].dispatch('mousemove');
  assert.deepEqual(lit(ids), [4], 'unarmed hover changes nothing');

  doc.dispatch('mousemove', { clientX: 0, clientY: 0 });
  doc.dispatch('mousemove', { clientX: 10, clientY: 0 });
  tiles[2].dispatch('mousemove');
  assert.deepEqual(lit(ids), [2]);
  doc.dispatch('keydown', { key: 'ArrowLeft' });
  assert.deepEqual(lit(ids), [3], 'a keyboard change moves the highlight off the hovered tile; ← goes down as h does');
  assert.equal(ids.pane.classList.contains('hidden'), true);
  doc.dispatch('keydown', { key: 'ArrowRight' });
  assert.deepEqual(lit(ids), [2], '→ goes up as l does');
  doc.dispatch('keydown', { key: 'ArrowLeft' });

  tiles[0].dispatch('mousemove');
  assert.deepEqual(lit(ids), [0]);
  tiles[3].dispatch('mousemove');
  assert.deepEqual(lit(ids), [3], 'an action tile is selected by hover too');
});

test('h steps down and l up through every tile; Enter/Space pick the pane row, or run an action-only tile', () => {
  const { hud, doc, ids, messages } = makeEnv();
  const payload = samplePayload({ activePane: 'eye_breaks' });
  payload.rail.push({ id: 'clear', actionId: 'clear_notifications', key: 'c', title: 'Clear Notifications' });
  hud.render(payload);
  const press = (key) => doc.dispatch('keydown', { key });

  press('Enter');
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'eye_breaks', id: 'short' }, 'a pane tile picks its row');
  press('h');
  assert.deepEqual(lit(ids), [3]);
  press(' ');
  assert.deepEqual(messages.pop(), { action: 'run', id: 'mic_mute' });
  press('h');
  press('h');
  assert.deepEqual(lit(ids), [5]);
  press('Enter');
  assert.deepEqual(messages.pop(), { action: 'run', id: 'clear_notifications' });
  press('h');
  assert.deepEqual(lit(ids), [0], 'wraps to the first tile');
  press('l');
  assert.deepEqual(lit(ids), [5], 'wraps to the last tile');
  press('l');
  press('Enter');
  assert.equal(messages.length, 0, 'the Shortcuts pane has no row to pick');
});

test('a click on a tile does what Enter does there; a tile key opens it', () => {
  const { hud, doc, ids, messages } = makeEnv();
  const payload = samplePayload();
  payload.rail[2].quick = { key: 'e', action: 'eye_break_due' };
  hud.render(payload);
  const tiles = ids.rail.querySelectorAll('.tile');

  doc.dispatch('keydown', { key: 'e' });
  assert.deepEqual(messages.pop(), { action: 'run', id: 'eye_break_due' }, 'quick key still fires');

  doc.dispatch('keydown', { key: 'b' });
  assert.deepEqual([lit(ids), ids['pane-title'].textContent, messages.length], [[2], 'Eye Break', 0]);
  tiles[0].dispatch('click');
  assert.deepEqual(lit(ids), [0]);
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'app_windows', id: '102' }, 'the selected row');

  tiles[3].dispatch('click');
  assert.deepEqual(messages.pop(), { action: 'run', id: 'mic_mute' });
  doc.dispatch('keydown', { key: 'm' });
  assert.deepEqual(messages.pop(), { action: 'run', id: 'mic_mute' });
  tiles[4].dispatch('click');
  assert.deepEqual([lit(ids), messages.length], [[4], 0], 'Shortcuts has nothing to run');
});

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

test('a tile naming a pane the payload lacks fails render', () => {
  const { hud } = makeEnv();
  const payload = samplePayload();
  delete payload.panes.all_windows;
  assert.throws(() => hud.render(payload), /"all_windows"/);
});

scenario = 'summary';
if (failures > 0) {
  note(`FAILED: ${failures} scenario(s)`);
  process.exit(1);
}
note('ALL PASSED');
