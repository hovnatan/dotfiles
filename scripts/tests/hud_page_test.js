// Unit tests for home/.config/Hammerspoon2/hud_page.js (Search filtering, Switch-to-Search
// handoff, bare s in normal HUD mode, keyboard and mouse behavior).
// Runs under Node 24 from scripts/tests/hud_test.sh.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { repo, clockText, filterRows, makeEnv, samplePayload, lit, test, finish } = require('./hud_page_harness.js');

test('filterRows matches multi-token case-insensitive substrings across title, tag, Emblem, app, detail in MRU order', () => {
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
  const withStatus = rows.map((r) =>
    r.id === '101' ? { ...r, status: { symbol: 'row-symbol:bell.fill', text: 'bell' } } : r,
  );
  assert.deepEqual(
    filterRows(withStatus, 'bell').map((r) => r.id),
    ['101'],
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
  assert.deepEqual(metaItems, [['mbp'], ['gsuite', '·', 'beta'], ['mbp', '·', 'minimized'], []]);

  const tags = rows.map((row) => row.querySelectorAll('.row-tag'));
  assert.deepEqual([...tags[1][0].classList.set], ['row-tag']);
  assert.deepEqual([...tags[1][1].classList.set], ['row-tag']);
  assert.equal(tags[0][0].style.width, undefined, 'tags size to their own text');
  assert.equal(tags[1][0].style.width, undefined);
});

test('Switch shows no hint and hands off to Search while preserving selection', () => {
  const { hud, ids, doc, messages } = makeEnv();
  hud.render(samplePayload({ switchMode: '⌘⇥' }));
  assert.equal(ids.shell.classList.contains('switching'), true);
  assert.equal(ids['pane-hint'].textContent, '');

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

test('startSearch straight after render opens in Search, focused at once', () => {
  const { hud, ids, messages } = makeEnv();
  hud.render(samplePayload({ switchMode: '⌘⇥' }));
  hud.startSearch();
  assert.equal(ids.shell.classList.contains('searching'), true);
  assert.equal(ids.shell.classList.contains('switching'), false);
  assert.equal(ids['pane-hint'].textContent, '4 / 4');
  assert.equal(ids['pane-search'].focused, true);
  assert.deepEqual(messages, []);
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

  ids['pane-search'].value = 'zzzz';
  ids['pane-search'].dispatch('input');
  assert.equal(ids['pane-hint'].textContent, '0 / 4');
  assert.equal(ids['pane-body'].children[0].textContent, 'No matches');
  assert.equal(doc.dispatch('keydown', { key: 'Enter' }), true);
  assert.equal(messages.length, 0);

  assert.equal(doc.dispatch('keydown', { key: 'Escape' }), true);
  assert.deepEqual(messages, []);
  assert.equal(ids['pane-search'].value, '');
  assert.equal(ids['pane-search'].focused, false);
  assert.equal(ids['pane-hint'].textContent, 'still searching');
  assert.equal(ids['pane-body'].querySelectorAll('.row').length, 4);
  assert.equal(doc.dispatch('keydown', { key: 'Escape' }), true);
  assert.deepEqual(messages.pop(), { action: 'cancel' });
});

test('Escape and the active Tile restore the selection and scroll from each Search', () => {
  const { hud, ids, doc, messages } = makeEnv();
  const body = ids['pane-body'];
  hud.render(samplePayload({ switchMode: '⌘⇥' }));
  const exits = [
    [2, () => doc.dispatch('keydown', { key: 'Escape' })],
    [3, () => ids.rail.children[1].dispatch('click')],
  ];
  for (const [index, leave] of exits) {
    hud.moveSelection(1);
    body.scrollTop = index * 30;
    hud.startSearch();
    ids['pane-search'].value = 'meet';
    ids['pane-search'].dispatch('input');
    assert.equal(body.scrollTop, 0);
    assert.equal(body.querySelectorAll('.row').length, 1);
    hud.setIcons({ chrome: 'native' });
    leave();
    assert.deepEqual(messages, []);
    assert.equal(ids.shell.classList.contains('switching'), false);
    assert.equal(ids.shell.classList.contains('searching'), false);
    assert.equal(body.scrollTop, index * 30);
    assert(body.querySelectorAll('.row')[index].classList.contains('selected'));
  }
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
  assert.equal(ids['pane-title'].textContent, '');
  assert.equal(ids['pane-hint'].textContent, '');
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
  assert.equal(ids['pane-hint'].textContent, 'still searching');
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
  assert.deepEqual(lit(ids), [1]);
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

  ids['pane-search'].value = 'general';
  ids['pane-search'].dispatch('input');
  tiles[0].dispatch('click');
  assert.equal(ids.shell.classList.contains('searching'), false);
  assert.deepEqual(lit(ids), [0]);
  assert.equal(ids['pane-hint'].textContent, '');
  assert.deepEqual(messages, []);
  assert.equal(ids['pane-body'].querySelectorAll('.row').length, 2);
  doc.dispatch('keydown', { key: 'Enter' });
  assert.deepEqual(messages.pop(), { action: 'pick', pane: 'app_windows', id: '102' });
});

test('Search keeps action Tiles one click away and opens Eye Break without starting a break', () => {
  const { hud, ids, messages } = makeEnv();
  hud.render(samplePayload());
  hud.startSearch();
  ids.rail.children[2].dispatch('click');
  assert.deepEqual(lit(ids), [2]);
  assert.equal(ids['pane-body'].querySelectorAll('.row-title')[0].textContent, 'Take a Short Break Now');
  assert.deepEqual(messages, []);
  hud.startSearch();
  ids.rail.children[3].dispatch('click');
  assert.deepEqual(messages, [{ action: 'run', id: 'mic_mute' }]);
});

test('only the Tile that starts a group is marked for the divider above it', () => {
  const { hud, ids } = makeEnv();
  hud.render(samplePayload());
  assert.deepEqual(
    ids.rail.children.map((t) => t.classList.contains('group-start')),
    [false, false, true, false, false],
  );
});

test('one rail tile is highlighted at most, whatever the pointer rests on', () => {
  const { hud, ids, doc } = makeEnv();
  // CSS :hover would light the tile under the pointer behind the page's back.
  const css = fs.readFileSync(path.join(repo, 'home/.config/Hammerspoon2/hud.css'), 'utf8');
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

test('the key of an action runs it whatever tile is active, and is a letter in Search', () => {
  const { hud, doc, messages } = makeEnv();
  hud.render(samplePayload({ keys: { t: 'night_shift' } }));
  doc.dispatch('keydown', { key: 't' });
  assert.deepEqual(messages.pop(), { action: 'run', id: 'night_shift' });
  doc.dispatch('keydown', { key: 't', metaKey: true });
  doc.dispatch('keydown', { key: 's' });
  doc.dispatch('keydown', { key: 't' });
  assert.equal(messages.length, 0);
});

test('a click on a tile does what Enter does there; a tile key opens it', () => {
  const { hud, doc, ids, messages } = makeEnv();
  hud.render(samplePayload());
  const tiles = ids.rail.querySelectorAll('.tile');

  doc.dispatch('keydown', { key: 'b' });
  assert.deepEqual([lit(ids), messages.length], [[2], 0]);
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

test('the clock under the rail shows the date and time at render and turns over on the minute', () => {
  assert.deepEqual(clockText(new Date(2027, 0, 3, 9, 5)), { date: 'Sun 3 Jan', time: '09:05' });

  const { hud, ids, clock } = makeEnv();
  hud.render(samplePayload());
  assert.deepEqual([ids['clock-date'].textContent, ids['clock-time'].textContent], ['Thu 10 Dec', '14:32']);
  assert.deepEqual(
    [...clock.timers.values()].map((t) => t.ms),
    [19750],
    'one timer, due as 14:33 starts',
  );

  clock.now = new Date(2026, 11, 10, 23, 59, 59, 990);
  hud.render(samplePayload());
  assert.equal(ids['clock-time'].textContent, '23:59');
  assert.equal(clock.timers.size, 1, 'a second opening leaves one timer, not two');

  clock.now = new Date(2026, 11, 11, 0, 0, 0, 2);
  const [due] = clock.timers.values();
  due.fn();
  assert.deepEqual([ids['clock-date'].textContent, ids['clock-time'].textContent], ['Fri 11 Dec', '00:00']);
  assert.deepEqual(
    [...clock.timers.values()].map((t) => t.ms),
    [59998],
  );
});

test('a tile naming a pane the payload lacks fails render', () => {
  const { hud } = makeEnv();
  const payload = samplePayload();
  delete payload.panes.all_windows;
  assert.throws(() => hud.render(payload), /"all_windows"/);
});

finish();
