// Every app's windows across all Spaces, the most recently used first, and one brought
// forward. Hammerspoon 2 finds the windows; the order is kept here (window_order.js),
// since its own counts every focus, however brief.
//
// So are the windows found: under the lock screen apps show accessibility no windows, and
// 2.0.0 forgets those it had. After the unlock it finds the ones on the Space in front
// only, for it looks for others among an app's first 2,000 accessibility elements, and
// Chrome's were at 14,935 and up (2026-12-25). A window kept here is asked itself whether
// it is still there. One on another Space since before Hammerspoon 2 started is missing
// until that Space is next shown.
const { run } = require('./run.js');

const DWELL = 2;
const SAVED = 'windows.order';

const log = require('./event_log.js').create('windows');
const { fail, guarded } = require('./failure.js').create('windows', log);
const order = require('./window_order.js').create();

// Any window of a standard role; the menu bar's own come and go as dialogs.
const filter = hs.windowfilter.create({}).rejectApp('MenuBarAgent');

// Each window found, by id, until it says it has closed.
const kept = new Map();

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
      // Those found by coming to another Space are told of by no event.
      windows();
    });
  });
}

// Locked, a window has no answer to give.
const isGone = (win) => !hs.power.isScreenLocked && (win.role !== 'AXWindow' || win.spaces.length === 0);

// Takes in what Hammerspoon 2 lists now, and returns every window there is, by id.
function windows() {
  const found = new Set();
  for (const win of filter.windows('focusedLast')) {
    kept.set(win.id, win);
    found.add(win.id);
  }
  for (const [id, win] of kept) if (!found.has(id) && isGone(win)) kept.delete(id);
  return kept;
}

const keep = (win) => kept.set(win.id, win);
filter.on('windowCreated', (win) => guarded(keep, win));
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

hs.power.on('screensDidLock', () => guarded(() => log(`locked: ${windows().size} windows`)));
hs.power.on('screensDidUnlock', () =>
  guarded(() => {
    const before = kept.size;
    log(`unlocked: ${windows().size} of ${before} windows still there`);
  }),
);

windows();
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

const bundleOf = (win) => win.application?.bundleID ?? '';

// Asked of the wanted alone: a title is a question to the window's app.
function listed(wanted) {
  const byId = windows();
  return order
    .sort([...byId.keys()])
    .filter((id) => wanted(byId.get(id)))
    .map((id) => {
      const win = byId.get(id);
      return {
        id,
        title: win.title ?? '',
        appName: win.application?.name ?? '',
        appBundleId: bundleOf(win),
        isMinimized: win.isMinimized,
        isCurrent: order.isCurrent(id),
      };
    });
}

// Every window, e.g. { id: 19321, title: '[vm/api]', appName: 'Ghostty',
// appBundleId: 'com.mitchellh.ghostty', isMinimized: false, isCurrent: true }.
// isCurrent is the window with the focus; no window has it with the focus on the desktop.
const all = () => listed(() => true);

// Those of the app `bundle`: out of `list` (all's) where the caller has it.
const ofApp = (bundle, list) =>
  list ? list.filter((win) => win.appBundleId === bundle) : listed((win) => bundleOf(win) === bundle);

// Whether `list` (all's, or an app's of them) begins with the current window. Not so when
// no window has the focus: a step from "the current one" then starts before the first.
const leadsWithCurrent = (list) => list[0]?.isCurrent === true;

// Brings the window `id` to front, switching to its Space.
function focus(id) {
  const win = kept.get(id);
  if (!win || isGone(win)) fail(`window ${id} has closed`);
  if (!win.focus()) fail(`macOS did not bring window ${id} forward`);
}

module.exports = { all, ofApp, leadsWithCurrent, focus };
