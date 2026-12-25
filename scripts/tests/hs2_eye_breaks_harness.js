// What the tests of Hammerspoon 2's eye-break timing share: a state on a short interval of
// its own, moved on by ticks as eye_breaks.js would, and terse checks. No hs calls.
//
//   const s = start();                      a state at at(0)
//   work(s, at(0), at(20), { ... })         ticks each 5 s, typing unless told otherwise
//   expect(events, 'returned@1025')         by kind and the seconds since at(0)
//   edgeTabLine(view.at(s, at(20)))         '+5m short', or 'hidden'
const assert = require('node:assert/strict');
const path = require('node:path');
const { repo } = require('./node_runner.js');

const config = path.join(repo, 'home/.config/Hammerspoon2');
const load = (name) => require(path.join(config, name));
const core = load('eye_breaks_core.js');
const view = load('eye_breaks_view.js');

const cfg = { ...core.defaults, breakAfter: 15 * 60 };
const T0 = 1800000000;
const at = (minutes, seconds = 0) => T0 + minutes * 60 + seconds;
const eq = (got, want, what) => assert.equal(got ?? null, want ?? null, what);

const start = (extra = {}) => core.create({ ...cfg, ...extra }, null, at(0)).state;
const restore = (s, now) => core.create(cfg, load('eye_breaks_saved.js').of(s), now);
const reloaded = (s, now) => view.at(restore(s, now).state, now);

function tick(s, now, { idleSince, ...seen } = {}) {
  const idle = idleSince === undefined ? 1 : now - idleSince;
  const events = core.tick(s, { now, idle, locked: false, watching: () => null, ...seen });
  return events.map((event) => ({ ...event, at: now }));
}

function work(s, from, to, seen) {
  const events = [];
  for (let now = from + 5; now <= to; now += 5) events.push(...tick(s, now, seen));
  return events;
}

const expect = (events, want) =>
  assert.equal(events.map(({ kind, at: when }) => `${kind}@${when - T0}`).join(' '), want);
const edgeTabLine = (v) => (v.edgeTab ? `${v.title} ${v.due}` : 'hidden');

module.exports = { load, core, view, cfg, at, eq, start, restore, reloaded, tick, work, expect, edgeTabLine };
