// Eye-break timing: the state machine behind eye_breaks.js, with no hs calls and no clock
// of its own; times are epoch seconds.
//
// Two clocks run side by side:
//
//   lastRestAt      the last moment the eyes really rested: a break that ran to its end, or
//                   time away. Closing a break's screen is none, so "+29m" is honest.
//   lastLongRestAt  the same for a rest of a long break's length
//
// A short break is due breakAfter past the last rest, a long one longBreakAfter past the
// last long rest. A break screen comes up only when asked for, and which one follows the
// long clock:
//
//   since a rest   since a 10 min rest   the break that comes
//   22m            45m                   short, 30 s
//   22m            1h17m                 long, 10 min
//
// A due break can be snoozed: none is due for that long, the rest clocks run on, and it
// comes back as overdue as it is. Or cancelled: given up, the next is due a whole interval
// on, and the rest clocks stay. Both outlast a reload.
//
//   rested last at 0:00     snoozed for 10m at 25:00    cancelled at 25:00
//   25:00                   "10m", none due             "20m", none due
//   35:00                   "+15m"                      "10m"
//   45:00                   "+25m"                      "+0m"
//
//                  asked for (edge-tab click, menu)
//     +---------+ ---------------------------------------> +----------+
//     | working |                                          | on break |
//     +---------+ <--------------------------------------- +----------+
//       |     ^     ran to its end -> rest (the clocks restart)
//       |     |     closed, cancelled -> no rest
//  away |     | input again ("returned")
//       v     |
//     +---------+
//     |  away   |  rest on every tick, once away for a break's length
//     +---------+  (a long rest once away for a long break's)
//
// Away is: the screen locked, no input for awayAfter with nothing keeping the display
// awake, or no tick for asleepAfter (the Mac slept).
//
// An app that keeps the display awake is someone watching (a video, a call): no rest, so
// the clocks run on, but the edge tab stays down over it. It still comes up for
// glimpseLength whenever it has not shown for glimpseEvery, so that a film does not bury a
// due break.
const saving = require('./eye_breaks_saved.js');

const MIN = 60;
const defaults = {
  breakLength: 30,
  longBreakLength: 10 * MIN,
  longBreakAfter: 75 * MIN,
  // Reading a page is no input either, so this is long (60 s reset the clock).
  awayAfter: 5 * MIN,
  // Several of eye_breaks.js's 30 s ticks, so that a late one is not taken for sleep.
  asleepAfter: 2 * MIN,
  returnSoundAfter: 5 * MIN, // back from this long away: a sound says the clock restarted
  breakAfter: 20 * MIN,
  glimpseEvery: 15 * MIN,
  glimpseLength: 5,
  snoozeFor: 10 * MIN,
  longSnoozeFor: 30 * MIN,
};

// Every number shown counts whole minutes, rounded down.
const wholeMinutes = (seconds) => Math.floor(seconds / MIN);

// 1380 -> "23m", 3900 -> "1h05m"
function fmt(seconds) {
  const minutes = wholeMinutes(seconds);
  return minutes < 60 ? `${minutes}m` : `${Math.floor(minutes / 60)}h${String(minutes % 60).padStart(2, '0')}m`;
}

// The seconds until each break is owed, 0 or less once it is; no snooze is in it.
function owedIn(s, now) {
  const from = Math.max(s.lastRestAt, s.cancelledAt ?? 0);
  const longFrom = Math.max(s.lastLongRestAt, s.longCancelledAt ?? 0);
  return { shortIn: s.cfg.breakAfter - (now - from), longIn: s.cfg.longBreakAfter - (now - longFrom) };
}

// The break due at `now`: 'long' (which wins when both are), 'short', or null, as under a
// break screen; the seconds until each is due; and those a snooze still runs, or null.
function dueAt(s, now) {
  let { shortIn, longIn } = owedIn(s, now);
  let snoozedFor = null;
  if (s.snoozedUntil && now < s.snoozedUntil) {
    snoozedFor = s.snoozedUntil - now;
    shortIn = Math.max(shortIn, snoozedFor);
    longIn = Math.max(longIn, snoozedFor);
  }
  let due = null;
  if (!s.onBreak) {
    if (longIn <= 0) due = 'long';
    else if (shortIn <= 0) due = 'short';
  }
  return { due, shortIn, longIn, snoozedFor };
}

// The eyes rested for `lasted` seconds, until `now`; returns whether it was a long rest.
// The edge tab has not been up since: what it showed was the break before.
function rest(s, now, lasted) {
  const long = lasted >= s.cfg.longBreakLength;
  s.lastRestAt = now;
  s.edgeTabUpAt = null;
  if (long) s.lastLongRestAt = now;
  return long;
}

// edgeTabUpAt: the last tick with nothing hiding the edge tab, or the start of the last
// glimpse; null when it has not been up since the last rest.
const sinceEdgeTabUp = (s, now) => now - (s.edgeTabUpAt ?? Number.NEGATIVE_INFINITY);

const startBreak = (s, now, long) => {
  s.onBreak = { from: now, long, length: long ? s.cfg.longBreakLength : s.cfg.breakLength };
};

// A state from what the last load saved (null on a first run), and a note on it for the log.
function create(cfg, saved, now) {
  const s = { cfg, edgeTab: true, lastTickAt: now, idleFor: 0, onBreak: null };
  rest(s, now, Number.POSITIVE_INFINITY);
  if (!saved) return { state: s, note: 'no saved state: clocks start now' };
  saving.restore(s, saved);
  // Hammerspoon was not running, so nobody counted. Rest here, not at the first tick,
  // which would greet a login with the return sound.
  const gap = now - s.lastTickAt;
  s.lastTickAt = now;
  if (gap >= cfg.asleepAfter) {
    rest(s, now, gap);
    return { state: s, note: `saved state restored; not running for ${fmt(gap)}, taken as rest` };
  }
  return { state: s, note: `saved state restored; ${fmt(now - s.lastRestAt)} since the last rest` };
}

// Whether the edge tab hides over what an app shows, and its glimpses.
function tickEdgeTab(s, now, wanted, holder, events) {
  const hiding = wanted ? holder : null;
  if (hiding !== (s.hiding ?? null)) {
    events.push({ kind: hiding ? 'edge_tab_hidden' : 'edge_tab_unhidden', app: hiding ?? s.hiding });
    s.hiding = hiding;
  }
  if (!hiding) {
    if (wanted) s.edgeTabUpAt = now;
  } else if (sinceEdgeTabUp(s, now) >= s.cfg.glimpseEvery) {
    s.edgeTabUpAt = now;
    events.push({ kind: 'edge_tab_glimpse', app: hiding });
  }
}

// Idle for awayAfter while an app keeps the display awake. The stretch, s.watch, is kept
// after it ends, for the menu: opening that is input, so "watching now" is over by then.
function tickWatching(s, now, idle, watching, events) {
  if (watching !== (s.watching ?? null)) {
    events.push({ kind: watching ? 'watching' : 'watching_ended', app: watching ?? s.watching });
    if (watching && !s.watching) s.watch = { from: now - idle };
    s.watching = watching;
  }
  if (watching) Object.assign(s.watch, { app: watching, to: now });
}

// Away since when, and the rest that is. Credited once it has lasted a break's length, so
// that a lock of 5 s is no break. `unseen` is how far back it began before this tick.
function tickAway(s, now, isAway, unseen, events) {
  const { cfg } = s;
  if (isAway) {
    s.awaySince ??= now - unseen;
    const away = now - s.awaySince;
    if (away >= cfg.breakLength) s.awayRest = { long: rest(s, now, away) };
  } else if (s.awaySince) {
    if (s.awayRest) {
      const away = now - s.awaySince;
      events.push({ kind: 'returned', away, sound: away >= cfg.returnSoundAfter, longRest: s.awayRest.long });
    }
    s.awaySince = null;
    s.awayRest = null;
  }
}

// Advances to `now`. `idle` is the seconds since the last input; watching() names an app
// keeping the display awake, or gives null. Returns what happened, for the log and sounds:
//   { kind: 'break_done', long, locked }          locked: nobody saw it end
//   { kind: 'returned', away, sound, longRest }
//   { kind: 'edge_tab_hidden' | 'edge_tab_unhidden' | 'edge_tab_glimpse', app }
//   { kind: 'watching' | 'watching_ended', app }
function tick(s, { now, idle, locked, watching }) {
  const { cfg } = s;
  const events = [];
  const gap = now - s.lastTickAt;
  s.lastTickAt = now;

  // Asked only when the answer is used, and not under a lock or after sleep, which are
  // away whatever plays.
  const asleep = gap >= cfg.asleepAfter;
  const idleLong = idle >= cfg.awayAfter;
  const edgeTabWanted = s.edgeTab && dueAt(s, now).due !== null;
  const holder = (idleLong || edgeTabWanted) && !locked && !asleep ? watching() : null;
  tickEdgeTab(s, now, edgeTabWanted, holder, events);
  tickWatching(s, now, idle, idleLong ? holder : null, events);

  // Idle time counts from when the watching stopped: a video that ends after 40 idle
  // minutes makes it away 5 minutes later, not at once.
  const idleFor = s.watch ? Math.min(idle, now - s.watch.to) : idle;
  s.idleFor = idleFor;
  // Kept as a stretch for the menu: the click that opens it ends the idle time.
  if (wholeMinutes(idleFor) >= 1) s.lastIdle = { from: now - idleFor, to: now };

  const isIdle = idleFor >= cfg.awayAfter;
  tickAway(s, now, locked || isIdle || asleep, Math.max(isIdle ? idleFor : 0, asleep ? gap : 0), events);

  // The break on screen runs out whether anyone is at the screen or not.
  const up = s.onBreak;
  if (up && now >= up.from + up.length) {
    rest(s, now, up.length);
    events.push({ kind: 'break_done', long: up.long, locked });
    s.onBreak = null;
  }
  return events;
}

// The user's actions.

const breakNow = (s, now) => startBreak(s, now, false);
const longBreakNow = (s, now) => startBreak(s, now, true);

// The due break; returns whether that is the long one. Not by dueAt: a snooze puts off the
// reminder, not which break is owed.
function dueBreakNow(s, now) {
  const long = owedIn(s, now).longIn <= 0;
  startBreak(s, now, long);
  return long;
}

// Takes the break screen down before its end. No rest, but for a long break that was up
// for a short one's length: that is a short rest. Returns whether it was so.
function closeBreak(s, now) {
  const lasted = s.onBreak ? now - s.onBreak.from : 0;
  const rested = s.onBreak !== null && lasted >= s.cfg.breakLength;
  if (rested) rest(s, now, lasted);
  s.onBreak = null;
  return rested;
}

// Returns whether a break was due; with none, nothing changes. The edge tab counts as not
// shown since: what comes due at the end is to show at once, video or not.
function snooze(s, now, long) {
  if (dueAt(s, now).due === null) return false;
  s.snoozedUntil = now + (long ? s.cfg.longSnoozeFor : s.cfg.snoozeFor);
  s.edgeTabUpAt = null;
  return true;
}

// Gives the due break up, with a long one the short one too. A break screen goes first, as
// closeBreak() takes it. Returns { due, rested }: which it was, null with none due, and
// what closeBreak() said.
function cancel(s, now) {
  const rested = closeBreak(s, now);
  const { due } = dueAt(s, now);
  if (due) {
    s.cancelledAt = now;
    if (due === 'long') s.longCancelledAt = now;
    s.edgeTabUpAt = null;
  }
  return { due, rested };
}

module.exports = {
  defaults,
  create,
  tick,
  breakNow,
  longBreakNow,
  dueBreakNow,
  closeBreak,
  snooze,
  cancel,
  setEdgeTab: (s, on) => {
    s.edgeTab = on;
  },
  fmt,
  wholeMinutes,
  dueAt,
  sinceEdgeTabUp,
};
