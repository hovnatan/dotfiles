// What the eye-break state (eye_breaks_core.js) shows at a moment. The menu bar and the
// edge tab show one number: the time until the next break is due, then how long it has
// been.
//
//   since a rest   since a 10 min rest   shown
//   17m            17m                   "3m"    plain: a short break in 3 min
//   49m            1h05m                 "+29m"  red: it is 29 min overdue
//   8m             1h17m                 "+2m"   purple: the long one is, 2 min
const core = require('./eye_breaks_core.js');

// Ahead it is rounded up, so that the last minute reads "1m", not "0m"; behind, down.
//   241 -> "5m", 0 -> "+0m", -1740 -> "+29m"
const countdown = (seconds) => (seconds > 0 ? core.fmt(seconds + 59) : `+${core.fmt(-seconds)}`);
const when = (seconds) => (seconds > 0 ? `due in ${core.fmt(seconds + 59)}` : `${core.fmt(-seconds)} overdue`);

// 30 -> "30s", 600 -> "10m"
const span = (seconds) => (seconds < 60 ? `${seconds}s` : core.fmt(seconds));

const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const timeText = (seconds) => {
  const t = new Date(seconds * 1000);
  return [t.getHours(), t.getMinutes()].map((n) => String(n).padStart(2, '0')).join(':');
};

// "Thu 10 Dec · 18:26", as the HUD writes them.
function clockText(now) {
  const t = new Date(now * 1000);
  return `${DAYS[t.getDay()]} ${t.getDate()} ${MONTHS[t.getMonth()]} · ${timeText(now)}`;
}

// What to show at `now`:
//   title           the menu bar's text and the edge tab's; "break" while one is on screen
//   breakScreen     { remaining, long, now } while a break is on screen, else null
//   due             'short', 'long' or null: colors both, and is what a click brings
//   overdueMinutes  the number in the title once due; the edge tab's height goes by it
//   edgeTab         whether the edge tab is up
//   hiddenBy        the app the edge tab stays down over, as of the last tick
//   glimpse         whether it is up over that app for a moment; ticks must then come by
//                   the second
//   idle            the time without input, "3m"; null under a minute
//   lastIdle        { from, to }: the last such time, running still or over
//   watched         { app, from, to }: an idle stretch that was no rest, until the next one
//   since, sinceLong, shortWhen, longWhen, shortLength, longLength, snoozed, edgeTabOn
function at(s, now) {
  const { due, shortIn, longIn, snoozedFor } = core.dueAt(s, now);
  const v = {
    due,
    since: now - s.lastRestAt,
    sinceLong: now - s.lastLongRestAt,
    shortWhen: when(shortIn),
    longWhen: when(longIn),
    shortLength: span(s.cfg.breakLength),
    longLength: span(s.cfg.longBreakLength),
    edgeTabOn: s.edgeTab,
    snoozed: snoozedFor === null ? null : countdown(snoozedFor),
    idle: core.wholeMinutes(s.idleFor) >= 1 ? core.fmt(s.idleFor) : null,
    lastIdle: s.lastIdle ?? null,
    watched: s.watch && s.watch.to > s.lastRestAt ? s.watch : null,
    breakScreen: null,
    edgeTab: false,
    hiddenBy: null,
    glimpse: false,
    overdueMinutes: null,
  };
  const up = s.onBreak;
  if (up) {
    v.breakScreen = { remaining: Math.max(0, up.from + up.length - now), long: up.long, now };
    v.title = 'break';
    return v;
  }
  const dueIn = due === 'long' ? longIn : Math.min(shortIn, longIn);
  v.title = countdown(dueIn);
  if (due) v.overdueMinutes = core.wholeMinutes(-dueIn);
  const wanted = s.edgeTab && due !== null;
  v.hiddenBy = wanted ? (s.hiding ?? null) : null;
  v.glimpse = v.hiddenBy !== null && core.sinceEdgeTabUp(s, now) < s.cfg.glimpseLength;
  v.edgeTab = wanted && (!v.hiddenBy || v.glimpse);
  return v;
}

module.exports = { at, span, clockText, timeText };
