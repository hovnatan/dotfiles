// Every app's windows across all Spaces, the most recently used first, and one brought
// forward. Hammerspoon 2 finds the windows; the order is kept here (window_order.js),
// since its own counts every focus, however brief.
//
// So are the windows found: under the lock screen apps show accessibility no windows, and
// 2.0.0 forgets those it had. After the unlock it finds the ones on the Space in front
// only, for it looks for others among an app's first 2,000 accessibility elements, and
// Chrome's were at 14,935 and up. A window kept here is asked itself whether
// it is still there. One on another Space since before Hammerspoon 2 started is missing
// until that Space is next shown.
//
// Finding them took 20 to 47 ms of an opening of the HUD, and asking each its title and
// whether it is minimized 7 to 8 more, so all() answers from what events and scans last
// told, and asks only the current window and the untracked ones.
const { run } = require('./run.js');

const DWELL = 2;
const SETTLE = 0.3; // seconds from a change to the scan: changes come in bursts
const SAVED = 'windows.order';

const log = require('./event_log.js').create('windows');
const { fail, guarded } = require('./failure.js').create('windows', log);
const order = require('./window_order.js').create();

// Any window of a standard role; the menu bar's own come and go as dialogs.
const filter = hs.windowfilter.create({}).rejectApp('MenuBarAgent');

// Each window found, by id, until it says it has closed: { win, appName, appBundleId,
// title, isMinimized, tracked }. Hammerspoon 2 has the tracked ones now, and so tells of
// their closing, title and minimized changes; the others are asked.
const kept = new Map();
let scanTimer = null;

let dwell = null;
// When the WindowServer started: window ids are given out anew by each one, so an order
// saved under another names other windows.
let session = null;

function stopDwell() {
  dwell?.stop();
  dwell = null;
}

function save(ids) {
  if (session) hs.userdefaults.set(SAVED, JSON.stringify({ session, ids }));
}

function onFocus(id) {
  stopDwell();
  if (!order.focus(id)) return;
  dwell = hs.timer.doAfter(DWELL, () => {
    dwell = null;
    guarded(() => {
      save(order.dwelled(id));
      // For windows Hammerspoon 2 finds later than SETTLE after coming to their Space.
      scan();
    });
  });
}

// Locked, a window has no answer to give.
const hasClosed = (win) => !hs.power.isScreenLocked && win.role !== 'AXWindow';
// Also one its app keeps out of sight. The Spaces take 1 ms a window: not for listed().
const isGone = (win) => hasClosed(win) || (!hs.power.isScreenLocked && win.spaces.length === 0);

const liveState = (win) => ({ title: win.title ?? '', isMinimized: win.isMinimized });

function keep(win) {
  const { name, bundleID } = win.application ?? {};
  kept.set(win.id, {
    win,
    appName: name ?? '',
    appBundleId: bundleID ?? '',
    ...liveState(win),
    tracked: true,
  });
}

function scan() {
  scanTimer?.stop();
  scanTimer = null;
  for (const one of kept.values()) one.tracked = false;
  for (const win of filter.windows('focusedLast')) keep(win);
  for (const [id, { win, tracked }] of kept) if (!tracked && isGone(win)) kept.delete(id);
}

function scanSoon() {
  scanTimer ??= hs.timer.doAfter(SETTLE, () => guarded(scan));
}

filter.on('windowCreated', (win) => guarded(keep, win));
for (const [event, changed] of [
  ['windowTitleChanged', (win) => ({ title: win.title ?? '' })],
  ['windowMinimized', () => ({ isMinimized: true })],
  ['windowUnminimized', () => ({ isMinimized: false })],
]) {
  filter.on(event, (win) =>
    guarded(() => {
      const one = kept.get(win.id);
      if (one) Object.assign(one, changed(win));
      else keep(win);
    }),
  );
}
// Closed, or forgotten under the lock screen.
filter.on('windowRejected', ({ id }) =>
  guarded(() => {
    if (kept.has(id)) kept.get(id).tracked = false;
    scanSoon();
  }),
);
// The windows found by coming to another Space are told of by no event of their own.
hs.screen.on('spaceChange', scanSoon);
filter.on('windowFocused', (win) =>
  guarded(() => {
    keep(win);
    onFocus(win.id);
  }),
);
filter.on('windowUnfocused', (win) =>
  guarded(() => {
    if (order.isCurrent(win.id)) stopDwell();
    order.unfocus(win.id);
  }),
);

hs.power.on('screensDidLock', () =>
  guarded(() => {
    scan();
    log(`locked: ${kept.size} windows`);
  }),
);
hs.power.on('screensDidUnlock', () =>
  guarded(() => {
    const before = kept.size;
    scan();
    log(`unlocked: ${kept.size} of ${before} windows still there`);
  }),
);

scan();
const focusedNow = hs.window.focusedWindow();
if (focusedNow) onFocus(focusedNow.id);

async function restore() {
  const { code, out, err } = await run('/bin/ps', ['-axo', 'lstart=,comm='], { label: 'ps', timeout: 10 });
  const started = out.split('\n').find((line) => line.trimEnd().endsWith('/WindowServer'));
  if (!started) fail(`ps lists no WindowServer (exit ${code}): ${err}`);
  session = started.trim();
  const saved = JSON.parse(hs.userdefaults.get(SAVED) ?? 'null');
  if (saved?.session === session) order.restore(saved.ids);
  log(`order: ${saved?.session === session ? `${saved.ids.length} windows restored` : 'none saved this session'}`);
}

guarded(restore);

function listed(wanted) {
  const out = [];
  for (const id of order.sort([...kept.keys()])) {
    const one = kept.get(id);
    if (!wanted(one)) continue;
    if (!one.tracked && hasClosed(one.win)) continue;
    const { win, appName, appBundleId } = one;
    const isCurrent = order.isCurrent(win.id);
    if (!one.tracked || isCurrent) Object.assign(one, liveState(win));
    out.push({ id: win.id, title: one.title, appName, appBundleId, isMinimized: one.isMinimized, isCurrent });
  }
  return out;
}

// Every window, e.g. { id: 19321, title: '[vm/api]', appName: 'Ghostty',
// appBundleId: 'com.mitchellh.ghostty', isMinimized: false, isCurrent: true }.
// isCurrent is the window with the focus; no window has it with the focus on the desktop.
const all = () => listed(() => true);

function ofApp(bundle, list) {
  const isOf = (one) => one.appBundleId === bundle;
  return list ? list.filter(isOf) : listed(isOf);
}

// Whether `list` (all's, or an app's of them) begins with the current window. Not so when
// no window has the focus: a step from "the current one" then starts before the first.
const leadsWithCurrent = (list) => list[0]?.isCurrent === true;

function focus(id) {
  const win = kept.get(id)?.win;
  if (!win || isGone(win)) fail(`window ${id} has closed`);
  if (!win.focus()) fail(`macOS did not bring window ${id} forward`);
}

module.exports = { all, ofApp, leadsWithCurrent, focus };
