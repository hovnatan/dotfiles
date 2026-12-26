// The HUD (hud.js) by keyboard:
//
//   Left ⌘ tapped alone   opens it centered, or closes it. Not in a chord, not held past
//                         MAX_TAP, and not Right ⌘, which is Superwhisper's
//   ⌘⇥ / ⇧⌘⇥              hold-to-switch over every window
//   ⌘` / ⇧⌘`              the same over the windows of the app in front. Zathura's viewers,
//                         each a process of its own, are one app here: windows go by
//                         bundle id
//
// A switch runs from its first key to ⌘ coming up:
//
//   ⌘⇥ --> the windows are listed, off the tap; the row after the window in front is
//          stepped to
//     ⌘ up within SHOW_DELAY --> that window comes forward, with no HUD
//     else, or at once if the HUD is up already --> the HUD, on that row. Its page owns
//              the selection from here: repeating the key or ↓ steps forward, ⇧ ↑ step
//              back, and ⌘ up commits it
//   a different switch key --> its own list, with no delay if the HUD is up
//   s --> the switch ends and the HUD opens (or stays open) in Search, so ⌘ can be
//         released to type
//   Esc, a pick by mouse, the HUD closed any other way --> the switch is over
//
// The keys are swallowed in a tap, so macOS's own switcher stays closed. No hotkey: ⌘
// tapped alone and ⌘ coming up are seen by a tap only.
const hud = require('./hud.js');
const shortcuts = require('./shortcuts.js');
const { create: createTap, keycode, modsOf } = require('./tap.js');
const windows = require('./windows.js');

const log = require('./event_log.js').create('cmd_tab');
const failure = require('./failure.js').create('cmd_tab', log);
const { guarded, defer } = failure;

const TYPES = hs.eventtap.eventTypes;
const LEFT_CMD = keycode('cmd');
const ESC = keycode('escape');
const SEARCH = keycode('s');

// The windows each switch key steps through (all, or those of the app in front), and what
// the HUD shows as held.
const SWITCH_KEYS = new Map([
  [keycode('tab'), { scope: 'all', held: '⌘⇥' }],
  [keycode('`'), { scope: 'app', held: '⌘`' }],
]);
const STEP_KEYS = new Map([
  [keycode('down'), 1],
  [keycode('up'), -1],
]);
const MAX_TAP = 300; // ms

// How long ⌘ stays down, from the switch key, before the HUD shows. Most switches are
// let go of sooner and need none: of 106 on 2026-12-01, with no delay, 33 ended before the
// HUD had rendered and 40 within 100 ms of it showing.
const SHOW_DELAY = 0.1; // seconds

// When Left ⌘ went down with nothing else held; null once a key, a click or another
// modifier has made it a chord.
let cmdDownAt = null;

// The switch under way, else null:
//   key          SWITCH_KEYS' entry for the key that began it
//   startedAt    when that was, in ms
//   steps        rows to step from the window in front, until the list comes
//   ending       commit or search, asked for before the list came
//   shiftDown    ⇧ is held, so only its next going down is a step back
//   list, index  the pane's windows and the one stepped to, once listed; -1 of none
//   app          the one in front when they were listed
//   allWindows   windows.all() from then
//   showTimer    shows the HUD after SHOW_DELAY
//   shown        the HUD has it, and its page the selection
let current = null;

const wrap = (index, count) => (count === 0 ? -1 : ((index % count) + count) % count);

function endSwitch() {
  current?.showTimer?.stop();
  current = null;
}

// Runs a step of the switch, which a failure ends: left standing, it would go on
// swallowing keys with nothing to show for them.
function switchStep(fn, ...args) {
  if (!guarded(fn, ...args)) endSwitch();
}

// ⌘ is up: what the switch `sw` came to goes forward.
function commit(sw) {
  if (sw.shown && hud.isOpen()) {
    hud.commitSwitch();
    return;
  }
  const target = sw.list[sw.index];
  if (hud.isOpen()) {
    if (!target) hud.close('switch over nothing');
    else hud.pickWindow(target.id);
    return;
  }
  if (!target) return;
  windows.focus(target.id);
  log(`${sw.key.held}: window ${target.id} forward, no HUD`);
}

function showHud(sw) {
  sw.showTimer = null;
  sw.shown = true;
  hud.openSwitch({ app: sw.app, list: sw.allWindows, scope: sw.key.scope, index: sw.index, held: sw.key.held });
}

// s was pressed: the switch `sw`, over, leaves the HUD in Search, shown now if it was not.
function search(sw) {
  log(`${sw.key.held}: search`);
  if (!sw.shown) showHud(sw);
  hud.startSearch();
}

function list(sw) {
  if (current !== sw) return;
  const app = hud.appInFront();
  const allWindows = windows.all();
  // Hammerspoon handles events while it waits for an app's answer: Esc or another switch
  // key may have come.
  if (current !== sw) return;
  sw.app = app;
  sw.allWindows = allWindows;
  sw.list = allWindows;
  if (sw.key.scope === 'app') sw.list = app ? windows.ofApp(app.bundle, allWindows) : [];
  // A step back from before the first row is onto the last, as from the first.
  const from = windows.leadsWithCurrent(sw.list) || sw.steps < 0 ? 0 : -1;
  sw.index = wrap(from + sw.steps, sw.list.length);
  log(`${sw.key.held}: over ${app?.bundle ?? 'no app'}, ${sw.list.length} windows`);
  if (sw.ending) {
    endSwitch();
    sw.ending(sw);
  } else if (hud.isOpen()) {
    showHud(sw);
  } else {
    const left = Math.max(0, SHOW_DELAY - (Date.now() - sw.startedAt) / 1000);
    sw.showTimer = hs.timer.doAfter(left, () => switchStep(showHud, sw));
  }
}

function step(delta) {
  if (current.list) current.index = wrap(current.index + delta, current.list.length);
  else current.steps += delta;
  if (current.shown) hud.stepSwitch(delta);
}

function cancel() {
  const sw = current;
  endSwitch();
  log(`${sw.key.held}: cancelled`);
  if (sw.shown) hud.close('switch cancelled');
}

// The switch ends in `ending` (commit or search): now, or when the list comes. The first
// one asked for is the one it gets.
function finish(ending) {
  const sw = current;
  if (sw.list) {
    endSwitch();
    defer(ending, sw);
  } else {
    sw.ending ??= ending;
  }
}

function startSwitch(key, shiftDown) {
  endSwitch();
  current = { key, startedAt: Date.now(), steps: shiftDown ? -1 : 1, shiftDown };
  defer(switchStep, list, current);
}

// Each of the handlers returns whether to swallow the event.
function onSwitchKey(keyCode, mods) {
  if (keyCode === ESC) {
    switchStep(cancel);
    return true;
  }
  const cmdOnly = mods.includes('cmd') && !mods.includes('ctrl') && !mods.includes('alt');
  if (keyCode === SEARCH && cmdOnly) {
    finish(search);
    return true;
  }
  const key = SWITCH_KEYS.get(keyCode);
  if (key && cmdOnly && key !== current.key) {
    startSwitch(key, mods.includes('shift'));
    return true;
  }
  const delta = key && cmdOnly ? 1 : STEP_KEYS.get(keyCode);
  if (delta) switchStep(step, delta);
  return delta !== undefined;
}

function onKeyDown(event) {
  cmdDownAt = null;
  const mods = modsOf(event);
  if (current) return onSwitchKey(event.keyCode, mods);
  const key = SWITCH_KEYS.get(event.keyCode);
  if (!key || (mods !== 'cmd' && mods !== 'shift+cmd')) return false;
  startSwitch(key, mods === 'shift+cmd');
  return true;
}

function onLeftCmd(mods) {
  if (mods.includes('cmd')) {
    cmdDownAt = mods === 'cmd' ? Date.now() : null;
    return;
  }
  if (cmdDownAt === null) return;
  const held = Date.now() - cmdDownAt;
  cmdDownAt = null;
  if (held > MAX_TAP) return;
  log(`left ⌘ tapped (${held} ms): HUD toggled`);
  defer(hud.toggle, 'left ⌘ tapped');
}

function onFlagsChanged(event) {
  const mods = modsOf(event);
  if (!current) {
    if (event.keyCode === LEFT_CMD) onLeftCmd(mods);
    else cmdDownAt = null;
    return false;
  }
  if (!mods.includes('cmd')) {
    cmdDownAt = null;
    finish(commit);
    return false;
  }
  const shift = mods.includes('shift');
  const stepsBack = shift && !current.shiftDown && !mods.includes('ctrl') && !mods.includes('alt');
  current.shiftDown = shift;
  if (stepsBack) switchStep(step, -1);
  return false;
}

// A click with ⌘ held makes it a chord, not a tap.
function onClick() {
  cmdDownAt = null;
  return false;
}

const HANDLERS = {
  [TYPES.keyDown]: onKeyDown,
  [TYPES.flagsChanged]: onFlagsChanged,
  [TYPES.leftMouseDown]: onClick,
  [TYPES.rightMouseDown]: onClick,
  [TYPES.otherMouseDown]: onClick,
};

createTap(Object.keys(HANDLERS).map(Number), (event) => HANDLERS[event.code](event), failure).start();

hud.onClose(() => {
  if (current?.shown) endSwitch();
});

for (const [keys, desc] of [
  ['Left ⌘', 'HUD, centered (tap)'],
  ['⌘⇥ / ⇧⌘⇥', 'Switch windows (HUD)'],
  ['⌘` / ⇧⌘`', 'Switch app windows (HUD)'],
]) {
  shortcuts.register({ group: 'Global', keys, desc });
}
