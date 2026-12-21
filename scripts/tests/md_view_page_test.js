// Unit tests for the md-view skill's page.js (home/.agents/skills/md-view/): what a table cell counts as,
// how two compare, which column a table's written order follows, and what a click on a heading does next.
// Runs under Node 24 from scripts/tests/md_view_test.sh. What the script does to a page (the keys, the help)
// needs a browser and is not checked here.
const assert = require('node:assert/strict');
const path = require('node:path');
const { repo, test, finish } = require('./node_runner.js');
const { cellValue, compare, orderedColumn, nextSort } = require(path.join(repo, 'home/.agents/skills/md-view/page.js'));

const numbers = (texts) => texts.map((text) => cellValue(text).number);
const values = (texts) => texts.map(cellValue);
const sorted = (texts, sign) =>
  values(texts)
    .sort((a, b) => compare(a, b, sign))
    .map((value) => value.text);

test('a cell counts as the number it starts with', () => {
  assert.deepEqual(numbers(['73 s / 821 s', '3/3', ' 9.0 s ', '-5', '0']), [73, 3, 9, -5, 0]);
  assert.deepEqual(
    numbers(['$0.21 / $0.63', '€12', '£ 3.5', '$1,200.50', '1,234,567']),
    [0.21, 12, 3.5, 1200.5, 1234567],
  );
  assert.equal(cellValue('2026-06-17').number, 2026);
});

test('a cell that starts with no number is its text', () => {
  assert.deepEqual(numbers(['-', 'not run', '', 'b-10', 'about 5']), [null, null, null, null, null]);
  assert.equal(cellValue('  padded  ').text, 'padded');
});

test('numbers sort as numbers, their ties and all text naturally', () => {
  assert.deepEqual(sorted(['23.2 s', '9.0 s', '1.10', '1.9'], 1), ['1.10', '1.9', '9.0 s', '23.2 s']);
  assert.deepEqual(sorted(['2026-12-01', '2026-06-17', '2025-01-01'], 1), ['2025-01-01', '2026-06-17', '2026-12-01']);
  assert.deepEqual(sorted(['b-10', 'a', 'b-9'], 1), ['a', 'b-9', 'b-10']);
  assert.deepEqual(sorted(['b-10', 'a', 'b-9'], -1), ['b-10', 'b-9', 'a']);
});

test('cells with no number go last both ways', () => {
  assert.deepEqual(sorted(['not run', '2/3', '-', '3/3'], 1), ['2/3', '3/3', '-', 'not run']);
  assert.deepEqual(sorted(['not run', '2/3', '-', '3/3'], -1), ['3/3', '2/3', 'not run', '-']);
});

test('the written order is that of the column that never steps back', () => {
  const dates = values(['2026-06-02', '2026-06-17', '2026-06-17', '2026-08-01', '2026-12-01']);
  const names = values(['m', 'a', 'z', 'b', 'k']);
  assert.deepEqual(orderedColumn([names, dates]), { column: 1, direction: 'ascending' });
  assert.deepEqual(orderedColumn([names, dates.toReversed()]), { column: 1, direction: 'descending' });
  assert.equal(orderedColumn([names, names]), null);
});

test('three forward steps are needed, so a short table has no such column', () => {
  assert.equal(orderedColumn([values(['1', '2', '3'])]), null);
  assert.equal(orderedColumn([values(['1', '1', '2', '2', '3'])]), null);
  assert.deepEqual(orderedColumn([values(['1', '2', '3', '4'])]), { column: 0, direction: 'ascending' });
});

test('of two ordered columns the one with more steps is it, the leftmost of equals', () => {
  const four = values(['1', '2', '3', '4', '4']);
  const five = values(['1', '2', '3', '4', '5']);
  assert.equal(orderedColumn([four, five]).column, 1);
  assert.equal(orderedColumn([five, five]).column, 0);
});

test('a heading goes up, down, then back to as written', () => {
  assert.equal(nextSort(null, false), 'ascending');
  assert.equal(nextSort('ascending', false), 'descending');
  assert.equal(nextSort('descending', false), null);
});

test("the written order's own column only turns round", () => {
  assert.equal(nextSort('ascending', true), 'descending');
  assert.equal(nextSort('descending', true), 'ascending');
});

finish();
