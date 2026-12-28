// Unit tests for the Shortcuts pane of home/.config/Hammerspoon2/hud_page.js: the Search
// it opens in, and the ways out of it.
// Runs under Node from scripts/tests/hud_test.sh.
const assert = require('node:assert/strict');
const { filterRows, makeEnv, samplePayload, lit, test, finish } = require('./hud_page_harness.js');

test('filterRows finds a shortcut by group, keys, description and the names of its modifiers', () => {
  const { rows } = samplePayload().panes.shortcuts;
  for (const [query, ...keys] of [
    ['', '⌥M', 'S', '⌘←'],
    ['mic', '⌥M'],
    ['option', '⌥M'],
    ['⌥m', '⌥M'],
    ['global cmd', '⌘←'],
    ['HUD', 'S'],
  ]) {
    assert.deepEqual(
      filterRows(rows, query).map((row) => row.keys),
      keys,
      query,
    );
  }
});

test('the Shortcuts pane opens in Search, where up and down scroll and Return does nothing', () => {
  const { hud, ids, doc, messages } = makeEnv();
  const body = ids['pane-body'];
  const scrolled = [];
  body.scrollBy = ({ top }) => scrolled.push(top);
  const shown = (name) => body.querySelectorAll(name).map((el) => el.textContent);
  hud.render(samplePayload({ activePane: 'shortcuts' }));
  assert.deepEqual(shown('.sc-group-name'), ['Global', 'HUD']);
  assert.equal(ids['pane-search'].focused, true);
  assert.equal(doc.dispatch('keydown', { key: 's' }), false, 's is typed');
  assert.equal(ids['pane-search'].placeholder, 'Search Shortcuts…');
  assert.equal(ids['pane-count'].textContent, '3 / 3');
  ids['pane-search'].value = 'mic';
  ids['pane-search'].dispatch('input');
  assert.deepEqual([shown('.sc-group-name'), shown('.sc-desc')], [['Global'], ['Mic mute']]);
  assert.equal(ids['pane-count'].textContent, '1 / 3');
  doc.dispatch('keydown', { key: 'ArrowDown' });
  doc.dispatch('keydown', { key: 'Enter' });
  assert.deepEqual([scrolled, messages], [[40], []]);

  ids['pane-search'].value = 'zzzz';
  ids['pane-search'].dispatch('input');
  assert.deepEqual(shown('.empty'), ['No matches']);
  doc.dispatch('keydown', { key: 'Escape' });
  assert.deepEqual([shown('.sc-desc').length, ids['pane-search'].value, messages], [3, '', []]);
  assert.deepEqual([ids.shell.classList.contains('searching'), ids['pane-search'].focused], [false, false]);
  doc.dispatch('keydown', { key: 'm' });
  assert.deepEqual(messages.pop(), { action: 'run', id: 'mic_mute' }, 'letters are keys again');
});

test('the Shortcuts pane is left by arrows and hover until something is typed, by a click always', () => {
  const { hud, ids, doc } = makeEnv();
  const search = ids['pane-search'];
  const tiles = () => ids.rail.querySelectorAll('.tile');
  const searching = () => [ids.shell.classList.contains('searching'), search.focused];
  hud.render(samplePayload());
  assert.equal(doc.dispatch('keydown', { key: '/' }), true, 'the key that opens it is not typed');
  assert.deepEqual([lit(ids), searching()], [[4], [true, true]]);
  doc.dispatch('keydown', { key: 'ArrowRight' });
  assert.deepEqual([lit(ids), searching()], [[3], [false, false]]);
  doc.dispatch('keydown', { key: 'ArrowLeft' });
  assert.deepEqual([lit(ids), searching()], [[4], [true, true]]);

  doc.dispatch('mousemove', { clientX: 0, clientY: 0 });
  doc.dispatch('mousemove', { clientX: 10, clientY: 0 });
  tiles()[1].dispatch('mousemove');
  assert.deepEqual([lit(ids), searching()], [[1], [false, false]]);
  tiles()[4].dispatch('mousemove');
  search.value = 'mic';
  search.dispatch('input');
  tiles()[1].dispatch('mousemove');
  assert.equal(doc.dispatch('keydown', { key: 'ArrowRight' }), false, 'it moves the caret');
  assert.deepEqual(lit(ids), [4]);
  tiles()[4].dispatch('click');
  assert.deepEqual([search.value, searching()], ['', [false, false]]);
  tiles()[0].dispatch('click');
  assert.deepEqual([lit(ids), searching()], [[0], [false, false]]);
});

test('Escape turns off the Search of the Shortcuts pane, S turns it on, a second Escape closes', () => {
  const { hud, ids, doc, messages } = makeEnv();
  const press = (key) => doc.dispatch('keydown', { key });
  const searching = () => ids.shell.classList.contains('searching');
  hud.render(samplePayload({ activePane: 'shortcuts' }));
  press('Escape');
  assert.deepEqual([searching(), lit(ids), messages], [false, [4], []]);
  press('s');
  assert.equal(searching(), true);
  press('Escape');
  press('Escape');
  assert.deepEqual(messages, [{ action: 'cancel' }]);
});

finish();
