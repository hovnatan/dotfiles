// The HUD: a rail and a pane, opened by the mouse with the pre-selected row under the
// pointer (so a middle click and a left click with no movement flip windows), or by key
// centered on the focused screen (cmd_tab.js: Left Command and the switch keys):
//
//   [ Rex              ]   [   current window                 ]
//   [ Chrome           ]   [ > * previous window (click here) ]
//   [ All Windows      ]   [   older window                   ]
//   [ Eye Break    12m ]   [                                  ]
//   [ Microphone  live ]   [                                  ]
//   [ Clear notif    2 ]   [                                  ]
//   [ Shortcuts        ]   [                                  ]
//     Thu 10 Dec  14:32    [                                  ]
//
//   plain middle click     opens it on the button's up, or closes it
//   Option + middle click  a native middle click for the app (a link in a new tab, a paste)
//   any other modifiers    unchanged
//
// The panel's own life is panel.js's; what the page shows, hud_payload.js's.
const clearNotifications = require('./clear_notifications.js');
const eyeBreaks = require('./eye_breaks.js');
const hudIcons = require('./hud_icons.js');
const hudPayload = require('./hud_payload.js');
const micMute = require('./mic_mute.js');
const nightShift = require('./night_shift.js');
const panel = require('./panel.js');
const rexSessions = require('./rex_sessions.js');
const shortcuts = require('./shortcuts.js');
const { create: createTap, modsOf } = require('./tap.js');
const theme = require('./ui_theme.js');
const windows = require('./windows.js');

const log = require('./event_log.js').create('hud');
const failure = require('./failure.js').create('hud', log);
const { fail, guarded, defer, report } = failure;

const { WINDOW_PANES, PINNED } = hudPayload;
const SIZES = theme.hud.sizes;
const INSET = SIZES['shell-border'] + SIZES['shell-pad'];
const WIDTH = 2 * INSET + SIZES['rail-w'] + SIZES.gap + theme.hud.paneW;
const HEIGHT = 2 * INSET + SIZES['pane-h'];
const POINTER_INSET = 40; // px from the pane's left edge to the pointer: inside the row
const MIDDLE = 2;
const TYPES = hs.eventtap.eventTypes;

let onClosed = () => {};

const view = panel.create({
  name: 'hud',
  page: 'hud.html',
  radius: SIZES['shell-radius'],
  log,
  failure,
  onSeen() {
    icons.flush();
    sessions.flush();
  },
  onClose: () => onClosed(),
  handlers: {
    cancel: () => view.close('cancelled'),
    run: ({ id }) => runAction(id),
    pick: ({ pane, id }) => pickRow(pane, id),
    // The answer to commitSwitch(): a window comes forward; a row of any other pane is not
    // run by letting go of a key.
    commit({ pane, id }) {
      if (WINDOW_PANES.has(pane) && id) pickWindow(id);
      else view.close(`switch over nothing (pane ${pane}, id ${id})`);
    },
  },
});

const icons = hudIcons.create({
  px: SIZES.icon,
  log,
  report,
  onReady(urls) {
    if (!view.isOpen()) return;
    view.call('setIcons', urls);
    content.sent(urls);
  },
});
const sessions = rexSessions.create({ log, report });
const content = hudPayload.create({ log, icons, sessions });

// Not picks, a break included: its screen takes no keyboard.
const ACTIONS = {
  mic_mute: micMute.toggle,
  clear_notifications: clearNotifications.clearAll,
  eye_break_due: eyeBreaks.dueBreakNow,
  night_shift: nightShift.toggle,
};

function runAction(id) {
  if (!Object.hasOwn(ACTIONS, id)) fail(`unknown action: ${id}`);
  view.close(`action ${id}`);
  guarded(ACTIONS[id]);
}

// Closes for the window `id`, which comes forward; returns whether it did.
const pickWindow = (id) => view.pick(`picked window ${id}`, windows.focus, Number(id));

function pickRow(pane, id) {
  if (WINDOW_PANES.has(pane)) {
    pickWindow(id);
    return;
  }
  if (pane !== 'eye_breaks') fail(`unknown pick: ${pane}:${id}`);
  view.close(`picked ${pane}:${id}`);
  guarded(eyeBreaks.choose, id);
}

const identity = (app) => (app ? { bundle: app.bundleID, name: app.name } : null);

// With its pre-selected row under `point`, or with none centered on the focused screen.
function frameAt(point, payload) {
  // The HUD floats above the Dock, whose strip a screen's `frame` leaves out.
  if (!point) return panel.centered(panel.focusedScreen().fullFrame, WIDTH, HEIGHT);
  const row = (payload.panes[payload.activePane].selected + 0.5) * SIZES.row;
  return {
    x: Math.floor(point.x - (INSET + SIZES['rail-w'] + SIZES.gap + POINTER_INSET)),
    y: Math.floor(point.y - (INSET + row)),
    w: WIDTH,
    h: HEIGHT,
  };
}

function showPayload(payload, app, point) {
  view.show(payload, frameAt(point, payload), (result) => {
    if (result?.rail !== payload.rail.length || result.pane !== payload.activePane) {
      fail(`unexpected render result: ${JSON.stringify(result)}`);
    }
    content.sent(payload.icons);
    return `pane ${payload.activePane}, over ${app?.bundle ?? 'no app'}`;
  });
}

function openAt(point, target) {
  const app = identity(target ?? panel.appInFront());
  showPayload(content.build({ app, windows: windows.all() }).payload, app, point);
}

// The app under `point`; null where nothing is. Asked for 0.2 s at most, for a hung app
// not to hold the button up.
function appAt(point) {
  const usual = hs.accessibilityTimeout;
  hs.accessibilityTimeout = 0.2;
  try {
    const pid = hs.ax.elementAtPoint(new HSPoint(point.x, point.y))?.pid;
    return pid ? hs.application.fromPID(pid) : null;
  } finally {
    hs.accessibilityTimeout = usual;
  }
}

// The middle button's gesture under way: null, 'open' or 'close' on its up, or 'native'
// for one passed on without its Option.
let gesture = null;
let target = null;

// Each returns whether to swallow the event.
const onButton = {
  [TYPES.otherMouseDown](event) {
    gesture = null;
    const mods = modsOf(event);
    if (view.isOpen()) {
      if (!mods) gesture = 'close';
    } else if (mods === 'alt') {
      gesture = 'native';
      event.flags = [];
    } else if (!mods) {
      target = appAt(event.location) ?? hs.application.frontmost();
      gesture = 'open';
    }
    return gesture === 'open' || gesture === 'close';
  },
  [TYPES.otherMouseDragged](event) {
    if (gesture === 'native') event.flags = [];
    return gesture !== 'native';
  },
  [TYPES.otherMouseUp](event) {
    const was = gesture;
    gesture = null;
    if (was === 'native') {
      event.flags = [];
      return false;
    }
    if (was === 'close') {
      view.close('middle click');
      return true;
    }
    const { x, y } = event.location;
    defer(openAt, { x, y }, target);
    return true;
  },
};

function onMouse(event) {
  if (event.buttonNumber !== MIDDLE || (!gesture && event.code !== TYPES.otherMouseDown)) return false;
  try {
    return onButton[event.code](event);
  } catch (err) {
    gesture = null;
    throw err;
  }
}
createTap(Object.keys(onButton).map(Number), onMouse, failure).start();

shortcuts.register({
  group: 'Global',
  keys: 'Middle-click',
  desc: 'HUD (⌥+Middle-click for native middle-click)',
});
for (const [keys, desc] of [
  ['W', 'Front app windows (when unpinned)'],
  ...PINNED.map(({ key, name }) => [key.toUpperCase(), `${name} windows`]),
  ['A', 'All windows'],
  ['B', 'Eye break'],
  ['E', 'Start due eye break'],
  ['M', 'Toggle mic mute'],
  ['N', 'Clear notifications'],
  ['T', 'Night Shift off / back to its schedule'],
  ['/ / ?', 'Shortcuts (type to search)'],
  ['S', 'Search active pane (also during Switch)'],
  ['J / K / ↑ / ↓', 'Next / previous row (⌃N / ⌃P / ⇥)'],
  ['H / L / ← / →', 'Next / previous rail tile'],
  ['1–9', 'Pick row by number'],
  ['↩ / Space / ⌃M', 'Pick row or run tile'],
  ['Esc', 'Leave Search or close HUD'],
  ['Q', 'Close HUD outside Search'],
]) {
  shortcuts.register({ group: 'HUD', keys, desc });
}

module.exports = {
  isOpen: view.isOpen,
  close: view.close,

  // The rest is for cmd_tab.js.
  toggle(why) {
    if (view.isOpen()) view.close(why);
    else openAt(null);
  },
  pickWindow,
  // The app a switch starts from, { bundle, name }: the one the HUD is over, when it is up.
  appInFront: () => identity(panel.appInFront()),
  // `fn` is called whenever the HUD closes, whatever closed it.
  onClose(fn) {
    onClosed = fn;
  },
  // Opens centered for a hold-to-switch: on the pane of `scope`'s windows ('all', or 'app'
  // for those of `app`), its row `index` selected, `held` the keys held; `list` is
  // windows.all(), which the caller has. From here the page has the selection:
  // stepSwitch() moves it, commitSwitch() brings it forward.
  openSwitch({ app, list, scope, index, held }) {
    const { payload, frontPane } = content.build({ app, windows: list });
    payload.activePane = scope === 'app' ? frontPane : 'all_windows';
    payload.panes[payload.activePane].selected = Math.max(0, index);
    payload.switchMode = held;
    showPayload(payload, app);
  },
  stepSwitch: (delta) => view.call('moveSelection', delta),
  commitSwitch: () => view.call('commit'),
  // The switch is over on the page, which turns to Search on its pane.
  startSearch: () => view.call('startSearch'),
};
