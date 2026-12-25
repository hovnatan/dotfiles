// What of the eye-break state (eye_breaks_core.js) outlives a reload: the clocks and what
// the user set. Not the break on screen, which a reload takes down.
const REQUIRED = { lastRestAt: 'number', lastLongRestAt: 'number', lastTickAt: 'number', edgeTab: 'boolean' };
const OPTIONAL = { cancelledAt: 'number', longCancelledAt: 'number', snoozedUntil: 'number' };
const FIELDS = { ...REQUIRED, ...OPTIONAL };

// Copies `saved` into the state `s`; one that does not fit throws.
function restore(s, saved) {
  for (const key of Object.keys(saved)) {
    if (!Object.hasOwn(FIELDS, key)) throw new Error(`saved state has an unknown field: ${key}`);
  }
  for (const [key, type] of Object.entries(FIELDS)) {
    const value = saved[key];
    if (value === undefined && Object.hasOwn(OPTIONAL, key)) continue;
    if (typeof value !== type) throw new Error(`saved state field ${key} is a ${typeof value}, not a ${type}`);
    s[key] = value;
  }
  if (s.lastLongRestAt > s.lastRestAt) throw new Error('saved state does not have lastLongRestAt <= lastRestAt');
  if ((s.longCancelledAt ?? 0) > (s.cancelledAt ?? 0)) {
    throw new Error('saved state does not have longCancelledAt <= cancelledAt');
  }
}

const of = (s) =>
  Object.fromEntries(
    Object.keys(FIELDS)
      .filter((key) => s[key] !== undefined)
      .map((key) => [key, s[key]]),
  );

// Whether two of()s, `a` the earlier, differ in nothing but what moves at every tick:
// lastTickAt, and a rest clock while time away runs on, which then equals it in both. Such
// a one need not be written at each second of a break.
//
//   a (written)              b (now)                  same?
//   rest 11:00, tick 11:20   rest 11:00, tick 11:21   yes: only the tick moved
//   rest 11:00, tick 11:20   rest 11:21, tick 11:21   no: a rest was credited
//   rest 11:21, tick 11:21   rest 11:22, tick 11:22   yes: that rest runs on
//   rest 11:22, tick 11:22   rest 11:30, tick 11:31   no: back, the clock runs
const sameButTick = (a, b) =>
  Object.keys(FIELDS).every(
    (key) => key === 'lastTickAt' || a[key] === b[key] || (a[key] === a.lastTickAt && b[key] === b.lastTickAt),
  );

module.exports = { restore, of, sameButTick };
