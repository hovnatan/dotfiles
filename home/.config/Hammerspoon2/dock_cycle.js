// A click on the Dock icon of the app in front walks that app's windows, the most
// recently used first (windows.js). macOS's own click walks them in the order of their
// Spaces, which "Automatically rearrange Spaces" keeps shuffling.
//
// A walk is the order as it was at its first click, so that each click goes one window
// further back, where asking again would flip between two. It ends when the pointer
// leaves the icon, or after WALK_IDLE seconds without a click.
//
// What the Dock no longer gets on the front app's icon, when that app has two windows or
// more: the plain click, the press-and-hold menu and the drag. Control-click still opens
// the menu.
const DOCK = 'com.apple.dock';
const HOVER = 'AXSelectedChildrenChanged';
const TYPES = hs.eventtap.eventTypes;
const DOCK_ZONE = 160; // points from the bottom edge; outside, app switches skip the Dock
// A walk left alone this long is over: the Dock does not tell of a pointer that left it hidden.
const WALK_IDLE = 5;

const log = require('./event_log.js').create('dock_cycle');
const failure = require('./failure.js').create('dock_cycle', log);
const { fail, guarded, defer } = failure;
const shortcuts = require('./shortcuts.js');
const { create: createTap, modsOf } = require('./tap.js');
const windows = require('./windows.js');

let dockPid = null;
let iconList = null; // the Dock's own, as accessibility shows it
let armedIcon = null;
let walk = null; // { bundle, ids, index, at, frame }
let downSwallowed = false;

// The frames assume a Dock at the bottom; update() says so of one on a side. A click is
// the icon's down to the screen's edge. Never on a hidden Dock's, whose top is below it.
const onIcon = (frame, point) => point.x >= frame.x && point.x <= frame.x + frame.w && point.y >= frame.y;

const screenBottom = () => {
  const bounds = hs.mouse.getCurrentScreen()?.fullFrame;
  return bounds ? bounds.y + bounds.h : null;
};

function dockUp(frame) {
  const bottom = screenBottom();
  return bottom !== null && frame.y + frame.h <= bottom;
}

function pointerNearBottom() {
  const bottom = screenBottom();
  return bottom !== null && hs.mouse.absolutePosition().y >= bottom - DOCK_ZONE;
}

function endWalk(why) {
  if (walk) log(`walk over: ${why}`);
  walk = null;
}

function disarm(why) {
  if (armedIcon) {
    tap.stop();
    log(`disarmed: ${why}`);
  }
  armedIcon = null;
  // A button held across this: its up goes to the Dock, which makes nothing of one
  // without its down.
  downSwallowed = false;
  // The Dock hiding under a pointer that stays put is no leaving.
  if (walk && !onIcon(walk.frame, hs.mouse.absolutePosition())) endWalk('pointer left the icon');
}

// The icon the Dock has selected: the one under the pointer, or the last one it was on.
function selectedIcon() {
  const icon = iconList.attributeValue('AXSelectedChildren')?.[0];
  return icon?.subrole === 'AXApplicationDockItem' ? icon : null;
}

// By name: v2 gives an icon's AXURL as an object JavaScript cannot read. WhatsApp's name
// starts with an invisible left-to-right mark.
const plainName = (name) => name?.replace(/[\u200e\u200f]/g, '').replace(/\.app$/, '');

function isIconOf(icon, app) {
  const title = plainName(icon.title);
  return Boolean(title) && (title === plainName(app.name) || title === plainName(hs.fs.displayName(app.bundlePath)));
}

function update(frontApp) {
  const icon = selectedIcon();
  const front = frontApp ?? hs.application.frontmost();
  if (!icon || !front || !isIconOf(icon, front)) {
    disarm('no icon of the front app under the pointer');
    return;
  }
  const orientation = iconList.attributeValue('AXOrientation');
  if (orientation !== 'AXHorizontalOrientation') {
    fail(`the Dock is on a side of the screen (${orientation}); only one at the bottom is handled`);
  }

  // The Dock names the icon again as the pointer leaves it upward. Not so of a Dock still
  // sliding in, which sends no second notification once up, nor of the icon's sides: the
  // pointer read as it crosses one can be a point short of it.
  const frame = icon.frame;
  if (!frame || (dockUp(frame) && hs.mouse.absolutePosition().y < frame.y)) {
    disarm('pointer off the icon');
    return;
  }
  if (!armedIcon) {
    log(`armed: pointer on ${front.name}'s icon`);
    tap.start();
  }
  armedIcon = icon;
}

function onDown(event) {
  if (modsOf(event)) return false;

  // The pointer left without the Dock saying so, or the app has quit and its icon with it.
  const frame = armedIcon.frame;
  const point = event.location;
  if (!frame || !onIcon(frame, point)) {
    const where = frame
      ? `(${Math.round(frame.x)}, ${Math.round(frame.y)}) ${Math.round(frame.w)} x ${Math.round(frame.h)}`
      : 'gone';
    disarm(`click off the icon: pointer (${Math.round(point.x)}, ${Math.round(point.y)}), icon ${where}`);
    return false;
  }

  const bundle = hs.application.frontmost()?.bundleID;
  if (!bundle) return false;
  const now = Date.now() / 1000;
  if (walk && walk.bundle !== bundle) endWalk('another app in front');
  else if (walk && now - walk.at > WALK_IDLE) endWalk(`${Math.round(now - walk.at)} s without a click`);

  if (!walk) {
    const all = windows.ofApp(bundle);
    const ids = all.filter((win) => !win.isMinimized).map((win) => win.id);
    if (ids.length < 2) {
      log(`${ids.length} of ${bundle}'s windows to walk, two needed: click left to the Dock`);
      return false;
    }
    walk = { bundle, ids, index: windows.leadsWithCurrent(all) ? 0 : -1 };
    log(`walk: ${ids.length} windows of ${bundle}`);
  }
  walk.at = now;
  walk.frame = frame;
  return true;
}

function onUp() {
  if (!walk) {
    log('click: its walk ended while the window before came forward; nothing to step');
    return;
  }
  walk.index = (walk.index + 1) % walk.ids.length;
  const id = walk.ids[walk.index];
  log(`click: window ${walk.index + 1} of ${walk.ids.length}, id ${id}`);
  defer(() => {
    if (!guarded(windows.focus, id)) endWalk('a window could not be brought forward');
  });
}

function onButton(event) {
  const upIsOurs = downSwallowed;
  downSwallowed = false;
  if (event.code === TYPES.leftMouseDown) {
    downSwallowed = onDown(event);
    return downSwallowed;
  }
  if (upIsOurs) onUp();
  return upIsOurs;
}
const tap = createTap([TYPES.leftMouseDown, TYPES.leftMouseUp], onButton, failure);

const onHover = () => guarded(update);

// A Dock restarted is another process, looked for at each app switch; the watcher of the
// old one goes with it.
function followDock() {
  const dock = hs.application.matchingBundleID(DOCK);
  if (!dock) {
    log('the Dock is not running; looking again at the next app switch');
    return;
  }
  if (dock.pid === dockPid) return;
  const found = dock
    .axElement()
    ?.children()
    .find((child) => child.role === 'AXList');
  if (!found) fail(`the Dock (pid ${dock.pid}) shows no list of icons to accessibility`);
  hs.ax.on(found, HOVER, onHover);
  iconList = found;
  dockPid = dock.pid;
  log(`watching the Dock (pid ${dockPid})`);
}

followDock();
if (!iconList) fail('the Dock is not running');

hs.application.on('didActivate', (app) =>
  guarded(() => {
    followDock();
    if (armedIcon || pointerNearBottom()) update(app);
  }),
);

update();

shortcuts.register({ group: 'Dock', keys: 'Click active icon', desc: 'Cycle app windows (MRU)' });
