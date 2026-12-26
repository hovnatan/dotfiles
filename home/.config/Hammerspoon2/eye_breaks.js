// Eye breaks: a menu-bar clock that counts down to the next break, the edge tab on the
// screen's right edge while one is due, and a break screen when it is clicked; no break
// comes up by itself. A short break, 30 seconds, is due 20 minutes after the last rest; a
// long one, 10 minutes, after 75 minutes without a rest of that length.
//
//   nothing due       menu bar  3m        plain: a break is due in 3 min
//   short break due   menu bar (+29m)     on red: it is 29 min overdue
//                     edge tab (+29m|     the same number
//   long break due    both      +2m       on purple
//
// The timing is eye_breaks_core.js (the state machine is drawn there), what it shows
// eye_breaks_view.js, the canvases eye_breaks_draw.js, the menu's lines eye_breaks_menu.js.
// Here are its senses and its actions:
//
//   a timer, each lock and unlock  \                        / log, sound, phone
//   idle time, display_wake         +--> core.tick --events--> menu bar, edge tab, screen
//   clicks, Option-9, Esc, menu    /                        \ hs.userdefaults
const TICK = 30; // seconds; nothing shown is finer than a minute
const FAST_TICK = 1; // a break's countdown, and the edge tab's glimpse over a video
const SAVED = 'eye_breaks.state';

const core = require('./eye_breaks_core.js');
const displayWake = require('./display_wake.js');
const drawing = require('./eye_breaks_draw.js');
const menuLines = require('./eye_breaks_menu.js');
const pill = require('./menubar_pill.js');
const { push } = require('./pushover.js');
const saving = require('./eye_breaks_saved.js');
const shortcuts = require('./shortcuts.js');
const toast = require('./toast.js');
const view = require('./eye_breaks_view.js');

const log = require('./event_log.js').create('eye_breaks');
const { fail, guarded, report } = require('./failure.js').create('eye_breaks', log);
const { span } = view;

const cfg = core.defaults;
// One late tick must not pass for sleep, which the core takes as rest.
if (cfg.asleepAfter < 3 * TICK) fail(`asleepAfter (${cfg.asleepAfter} s) must be at least 3 ticks (${3 * TICK} s)`);

const clock = () => Math.floor(Date.now() / 1000);

function load() {
  try {
    return core.create(cfg, JSON.parse(hs.userdefaults.get(SAVED) ?? 'null'), clock());
  } catch (err) {
    return fail(
      `${err.message}. Clear it in Hammerspoon 2's console: hs.userdefaults.clear("${SAVED}"), then hs.reload()`,
    );
  }
}
const { state, note } = load();
log(note);

const act = {};
const draw = drawing.create(cfg, act);

const { menu, show } = pill.create('eye_breaks');
const showTitle = (title, due) => show(title, due && drawing.dueColor(due));

let stopped = false; // gave up after an error; only a reload starts it again
let timer = null;
let period = null;
let locked = hs.power.isScreenLocked;
if (locked) log('loaded under a locked screen');

function schedule(seconds) {
  if (seconds === period) return;
  timer?.stop();
  period = seconds;
  timer = hs.timer.doEvery(seconds, tick);
}

// Saved for the next load. A tick that moved nothing but the time is written only once the
// last write is half a regular tick old: a write is the whole preferences file.
let written = null;
function save() {
  const now = saving.of(state);
  if (written && saving.sameButTick(written, now) && now.lastTickAt - written.lastTickAt < TICK / 2) return;
  hs.userdefaults.set(SAVED, JSON.stringify(now));
  written = now;
}

function render() {
  const v = view.at(state, clock());
  showTitle(v.title, v.due);
  draw.edgeTab(v.edgeTab ? { text: v.title, due: v.due, overdueMinutes: v.overdueMinutes, idle: v.idle } : null);
  draw.breakScreen(v.breakScreen);
  save();
  schedule(v.breakScreen || v.glimpse ? FAST_TICK : TICK);
  return v;
}

function returnSound() {
  const sound = hs.sound.named('Glass');
  if (!sound) fail('no system sound named Glass');
  sound.volume = 0.3;
  sound.play();
}

// A break that ended under the lock screen, where nothing shows it. A push that failed has
// nobody at the screen to alert, so it is only logged.
async function tellPhone(long) {
  const length = span(long ? cfg.longBreakLength : cfg.breakLength);
  const { sent, detail } = await push('Eye break over', `The ${length} break has ended.`);
  log(`phone: ${sent ? '' : 'NOT told, '}${detail}`);
}

const restarted = (long) => (long ? 'both clocks restarted' : 'clock restarted');
const held = ({ kind, name }) => `keeps the display awake (${kind} "${name}")`;
const EVENTS = {
  break_done({ long, locked: unseen }) {
    log(`${long ? 'long break' : 'break'} done: ${restarted(long)}`);
    if (unseen) tellPhone(long).catch((err) => log(`phone: NOT told, ${err.message}`));
  },
  returned({ away, longRest, sound }) {
    log(`back after ${away} s away: ${restarted(longRest)}`);
    if (sound) returnSound();
  },
  edge_tab_hidden: ({ app }, holder) => log(`edge tab hidden: ${app} ${held(holder)}`),
  edge_tab_glimpse: ({ app }) =>
    log(`edge tab up for ${span(cfg.glimpseLength)} over ${app}: not shown for ${span(cfg.glimpseEvery)}`),
  edge_tab_unhidden: ({ app }) => log(`edge tab no longer hidden: ${app} let the display go, or no break is due`),
  watching: ({ app }, holder) => log(`idle but not away: ${app} ${held(holder)}`),
  watching_ended: ({ app }) => log(`${app} no longer holds the clock (input, lock, or it let the display go)`),
};

function step() {
  let holder = null;
  const watching = () => {
    holder = displayWake.watching();
    return holder?.app ?? null;
  };
  const idle = hs.hostinfo.idleTime();
  if (idle === null) fail('macOS gave no idle time');
  for (const event of core.tick(state, { now: clock(), idle, locked, watching })) EVENTS[event.kind](event, holder);
  render();
}

// An error would come again at every tick: stop, take down a break screen that nothing
// would now end, and say so where a frozen clock would look alive.
function tick() {
  if (stopped || guarded(step)) return;
  stopped = true;
  timer?.stop();
  draw.breakScreen(null);
  draw.edgeTab(null);
  showTitle('breaks: error', null);
  log('stopped after the error above; reload Hammerspoon 2 once it is fixed');
}

// A lock is away for certain, where idle time is a guess. Ticked as it happens, and the
// unlock once still locked, which is where a lock of a break's length counts as rest.
hs.power.on('screensDidLock', () => {
  locked = true;
  log('screen locked');
  tick();
});
hs.power.on('screensDidUnlock', () => {
  tick();
  locked = false;
  log('screen unlocked');
  tick();
});

// An action: change(now), then a step, for whether the edge tab shows hangs on what a tick
// sees; then the log, with the detail `change` returns.
function action(what, change) {
  return () => {
    if (stopped) {
      toast.show('eye_breaks: stopped after an error; reload Hammerspoon 2', { tone: 'red', seconds: 4 });
      return;
    }
    const clean = guarded(() => {
      const detail = change(clock());
      step();
      log(what + (detail || ''));
    });
    if (!clean) draw.breakScreen(null);
  };
}

const SHORT_REST = ', a long break up long enough for a short rest: clock restarted';
const snoozing = (long) =>
  action('due break snoozed', (now) =>
    core.snooze(state, now, long)
      ? `: none is due for ${span(long ? cfg.longSnoozeFor : cfg.snoozeFor)}`
      : ': none was due, nothing changed',
  );

Object.assign(act, {
  breakNow: action('break asked for', (now) => core.breakNow(state, now)),
  longBreakNow: action('long break asked for', (now) => core.longBreakNow(state, now)),
  dueBreakNow: action('break asked for', (now) => core.dueBreakNow(state, now) && ': the long one, which was due'),
  closeBreak: action('break screen closed', (now) => core.closeBreak(state, now) && SHORT_REST),
  snooze: snoozing(false),
  longSnooze: snoozing(true),
  cancel: action('due break cancelled', (now) => {
    const { due, rested } = core.cancel(state, now);
    return (due ? `: the ${due} one` : ': none was due') + (rested ? SHORT_REST : '');
  }),
  lock() {
    log('lock asked for');
    hs.power.lockScreen();
  },
});

// Not under a break screen: there the press would start its countdown again.
shortcuts.bind(['alt'], '9', { id: 'eye_break_due', group: 'Global', desc: 'Start due eye break' }, () => {
  if (!draw.isBreakScreenUp()) act.dueBreakNow();
});

// Built and drawn at each click, so that the menu bar's number is the one its lines explain.
function menuItems() {
  try {
    const v = stopped ? view.at(state, clock()) : render();
    const on = !v.edgeTabOn;
    return menuLines.items(
      v,
      cfg,
      act,
      action(`edge tab ${on ? 'on' : 'off'}`, () => core.setEdgeTab(state, on)),
    );
  } catch (err) {
    report(err);
    return [{ title: `eye_breaks: ${err.message}`, disabled: true }];
  }
}
menu.setMenu(menuItems);

schedule(TICK);
tick();

module.exports = {
  dueBreakNow: act.dueBreakNow,
  // For the HUD's Tile and pane: view.at()'s fields, whether it stopped, the due break's
  // tone, and the pane's rows, of which choose() runs the one with that id.
  status() {
    const v = view.at(state, clock());
    return {
      ...v,
      stopped,
      dueTone: v.due && drawing.dueTone(v.due),
      rows: menuLines.hudRows(v, cfg, act, shortcuts.keysFor('eye_break_due')),
      lastIdleLine: menuLines.lastIdleLine(v),
    };
  },
  choose(id) {
    const row = menuLines.hudRows(view.at(state, clock()), cfg, act).find((one) => one.id === id);
    if (!row) fail(`no such choice: ${id}`);
    row.fn();
  },
};
