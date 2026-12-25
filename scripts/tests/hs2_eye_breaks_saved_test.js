// Hammerspoon 2's eye_breaks_saved.js: what of the eye-break state a reload keeps, and when
// it is worth a write.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const {
  load,
  core,
  view,
  cfg,
  at,
  start,
  restore,
  reloaded,
  tick,
  work,
  expect,
} = require('./hs2_eye_breaks_harness.js');
const saving = load('eye_breaks_saved.js');

test('a reload keeps the clocks and the edge tab setting', () => {
  const s = start();
  work(s, at(0), at(12));
  core.setEdgeTab(s, false);
  assert.deepEqual(saving.of(s), { lastRestAt: at(0), lastLongRestAt: at(0), lastTickAt: at(12), edgeTab: false });
  const v = reloaded(s, at(12, 2));
  assert.deepEqual([v.since, v.edgeTabOn], [722, false]);
});

test('not running for long is rest, with no "returned" to greet a login', () => {
  const s = start();
  work(s, at(0), at(12));
  const short = reloaded(s, at(15));
  assert.deepEqual([short.since, short.sinceLong], [0, 900]);
  const { state, note } = restore(s, at(50));
  const long = view.at(state, at(50));
  assert.deepEqual([long.since, long.sinceLong], [0, 0]);
  assert.match(note, /taken as rest/);
  expect(work(state, at(50), at(50, 10)), '');
});

test('it is worth a write when more than the time has moved', () => {
  const s = start();
  work(s, at(0), at(10));
  let written = saving.of(s);
  const same = (what, want) => assert.equal(saving.sameButTick(written, saving.of(s)), want, what);
  tick(s, at(10, 5));
  same('a tick at the screen', true);
  core.setEdgeTab(s, false);
  same('the edge tab switched off', false);
  written = saving.of(s);
  work(s, at(10, 5), at(10, 35), { locked: true });
  same('25 s into a lock, nothing credited', true);
  tick(s, at(10, 40), { locked: true });
  same('the rest credited at 30 s', false);
  written = saving.of(s);
  work(s, at(10, 40), at(20, 5), { locked: true });
  same('that rest running on', true);
  tick(s, at(20, 10), { locked: true });
  same('a long rest, at 10 min', false);
  written = saving.of(s);
  work(s, at(20, 10), at(25), { locked: true });
  same('which runs on in its turn', true);
  expect(tick(s, at(25, 5)), 'returned@1505');
  same('back at the screen', false);
});

test('saved state that does not fit throws', () => {
  const good = { lastRestAt: 1, lastLongRestAt: 1, lastTickAt: 3, edgeTab: true };
  for (const [change, message] of [
    [{ edgeTab: 'yes' }, /edgeTab is a string, not a boolean/],
    [{ lastTickAt: undefined }, /lastTickAt is a undefined, not a number/],
    [{ lastLongRestAt: 2 }, /lastLongRestAt <= lastRestAt/],
    [{ cancelledAt: 'x' }, /cancelledAt is a string, not a number/],
    [{ longCancelledAt: 2 }, /longCancelledAt <= cancelledAt/],
    [{ surprise: 1 }, /unknown field: surprise/],
  ]) {
    assert.throws(() => core.create(cfg, { ...good, ...change }, at(0)), message);
  }
});

test('lengths of time are written in whole minutes', () => {
  for (const [seconds, text] of [
    [0, '0m'],
    [59, '0m'],
    [1380, '23m'],
    [3600, '1h00m'],
    [3900, '1h05m'],
  ]) {
    assert.equal(core.fmt(seconds), text);
  }
});

finish();
