// Option-0 dismisses every notification banner on screen. macOS has no shortcut for it,
// and Persistent banners wait until dismissed.
//
// Banners are elements of the NotificationCenter process that accessibility exposes with
// named actions, not buttons to click:
//   AXNotificationCenterAlert       one banner       -> "Close"
//   AXNotificationCenterAlertStack  grouped banners  -> "Clear All"
// The names come as "Name:Close\nTarget:0x0\nSelector:(null)", so they are matched on the
// "Name:" line. They are English here: in another system language, or once macOS renames
// them, the banners that could not be closed are alerted.
const BUNDLE_ID = 'com.apple.notificationcenterui';
const ACTIONS = {
  AXNotificationCenterAlert: 'Name:Close',
  AXNotificationCenterAlertStack: 'Name:Clear All',
};
const MAX_PASSES = 3;
const PASS_DELAY = 0.4; // seconds for the closed banners to leave the tree

const log = require('./event_log.js').create('clear_notifications');
const { fail, guarded } = require('./failure.js').create('clear_notifications', log);
const shortcuts = require('./shortcuts.js');

let timer = null;
let count = 0; // null when the banners could not be read

// A stack counts as one banner; its children are its texts, not further banners.
const bannersIn = (element) =>
  ACTIONS[element.subrole] ? [element] : element.children().flatMap((child) => bannersIn(child));

// The banners on screen, or null while no Notification Center runs (launchd starts it on
// demand). Only its windows are walked: its menu bar is a large tree with none.
function bannersIfRunning() {
  const app = hs.application.matchingBundleID(BUNDLE_ID)?.axElement();
  if (!app) return null;
  return (app.attributeValue('AXWindows') ?? []).flatMap((window) => bannersIn(window));
}

function refresh() {
  const before = count;
  try {
    count = bannersIfRunning()?.length ?? 0;
  } catch (err) {
    log(`the notification banners could not be read: ${err.message}`);
    count = null;
  }
  return count !== before;
}

function press(banner) {
  const action = banner.actionNames().find((name) => name.includes(ACTIONS[banner.subrole]));
  if (!action) fail(`no ${ACTIONS[banner.subrole]} action on ${banner.subrole}: ${banner.elementDescription}`);
  banner.performAction(action);
}

// A pass presses every banner; the next, once the tree has settled, catches those that were
// queued behind them.
function pass(n) {
  timer = null;
  const banners = bannersIfRunning();
  if (!banners) fail('Notification Center is not running');
  if (banners.length === 0) {
    log(n === 1 ? 'no banners' : `cleared in ${n - 1} passes`);
    return;
  }
  if (n > MAX_PASSES) {
    const left = banners.map((banner) => banner.elementDescription).join('; ');
    fail(`${banners.length} banner(s) left after ${MAX_PASSES} passes: ${left}`);
  }
  for (const banner of banners) press(banner);
  count = 0;
  timer = hs.timer.doAfter(PASS_DELAY, () => guarded(pass, n + 1));
}

function clearAll() {
  timer?.stop();
  pass(1);
}

shortcuts.bind(['alt'], '0', { group: 'Global', desc: 'Clear all notifications' }, () => guarded(clearAll));

module.exports = { clearAll, bannersIfRunning, refresh, count: () => count };
