// The eye breaks' menu-bar menu, from what eye_breaks_view.js shows at the click, and the
// break choices in it, which are the rows of the HUD's pane too. `act` is eye_breaks.js's actions.
const { fmt } = require('./eye_breaks_core.js');
const { span, timeText } = require('./eye_breaks_view.js');

const line = (title) => ({ title, disabled: true });

// Always all of them, so the menu keeps its shape. With a snooze running its line says why
// the edge tab is down.
function choices(v, cfg, act) {
  const disabled = !v.due;
  return [
    { id: 'short', title: `Take a ${v.shortLength} Break Now`, fn: act.breakNow, disabled: false },
    { id: 'long', title: `Take a ${v.longLength} Break Now`, fn: act.longBreakNow, disabled: false },
    {
      id: 'snooze',
      title: v.snoozed ? `Break snoozed, ${v.snoozed} left` : `Snooze This Break for ${span(cfg.snoozeFor)}`,
      fn: act.snooze,
      disabled,
    },
    {
      id: 'long_snooze',
      title: `Snooze This Break for ${span(cfg.longSnoozeFor)}`,
      fn: act.longSnooze,
      disabled,
    },
    { id: 'cancel', title: 'Cancel This Break', fn: act.cancel, disabled },
  ];
}

const LENGTHS = { short: 'Short', long: 'Long' };

// The choices as the HUD's rows: a due break first, by its keys `dueKeys`, and beside each
// break when it is due.
function hudRows(v, cfg, act, dueKeys) {
  const details = { short: `${v.shortLength} · ${v.shortWhen}`, long: `${v.longLength} · ${v.longWhen}` };
  const rows = choices(v, cfg, act).map((choice) =>
    LENGTHS[choice.id]
      ? { ...choice, title: `Take a ${LENGTHS[choice.id]} Break Now`, detail: details[choice.id] }
      : choice,
  );
  if (!v.due) return rows;
  const title = `Start Due ${LENGTHS[v.due]} Break`;
  return [{ id: 'due', title, detail: details[v.due], badge: dueKeys, fn: act.dueBreakNow }, ...rows];
}

// "Last idle: 7m (12:05-12:12)". The click or key that shows it ended the idle time.
function lastIdleLine({ lastIdle }) {
  if (!lastIdle) return 'Last idle: none of a minute yet';
  const { from, to } = lastIdle;
  return `Last idle: ${fmt(to - from)} (${timeText(from)}-${timeText(to)})`;
}

function items(v, cfg, act, toggleEdgeTab) {
  const { shortLength, longLength, hiddenBy, watched } = v;
  const lines = [
    line(`${shortLength} break: ${v.shortWhen} (last rest ${fmt(v.since)} ago)`),
    line(`${longLength} break: ${v.longWhen} (last ${longLength} rest ${fmt(v.sinceLong)} ago)`),
    line(lastIdleLine(v)),
  ];
  if (hiddenBy) {
    const often = `up ${span(cfg.glimpseLength)} every ${span(cfg.glimpseEvery)}`;
    lines.push(line(`Edge tab hidden: ${hiddenBy} keeps the display awake (${often})`));
  }
  // An app named here with no video on screen belongs in display_wake.js's IGNORED.
  if (watched) {
    const times = `${timeText(watched.from)}-${timeText(watched.to)}`;
    lines.push(line(`Idle ${times} was not rest: ${watched.app} kept the display awake`));
  }
  return [
    ...lines,
    { title: '-' },
    ...choices(v, cfg, act),
    { title: '-' },
    { title: 'Show Edge Tab', checked: v.edgeTabOn, fn: toggleEdgeTab },
  ];
}

module.exports = { hudRows, lastIdleLine, items };
