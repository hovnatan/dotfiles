// The Tiles of the HUD's Rail, top to bottom, each with its icon: its app's own for a Tile
// of one app's windows, an SF Symbol for the others.
//
//   tiles({ eye: eyeBreaks.status(), mic: micMute.status(), notifications: 2,
//           lists: [{ pane, key, name, bundle }, ...], appearance: 'dark' })
const icons = require('./hud_icons.js');
const symbols = require('./hud_symbols.js');
const theme = require('./ui_theme.js');

const { symbolPt, sizes } = theme.hud;
const NAMES = ['eye', 'mic', 'mic.slash', 'macwindow', 'macwindow.on.rectangle', 'bell', 'keyboard'];
const SYMBOL = Object.fromEntries(
  NAMES.map((name) => [name, symbols.draw('symbol:', name, symbolPt, sizes['tile-icon'])]),
);

// The symbol stands in where the app has no icon, or there is no app.
const windowTile = ({ pane, key, name, bundle }, appearance) => ({
  id: pane,
  pane,
  key,
  title: name,
  symbol: SYMBOL.macwindow,
  ...icons.refs(appearance, bundle),
});

function eyeBreakTile(eye) {
  // The page draws a divider above a groupStart.
  const tile = { id: 'eye_breaks', pane: 'eye_breaks', key: 'b', symbol: SYMBOL.eye, groupStart: true };
  if (eye.stopped) {
    return { ...tile, title: 'Eye Break Stopped', sub: 'Reload Hammerspoon', badge: 'OFF', badgeTone: 'red' };
  }
  tile.quick = { key: 'e', action: 'eye_break_due' };
  if (eye.due) return { ...tile, title: 'Eye Break', badge: eye.title, badgeTone: eye.dueTone };
  if (eye.snoozed) return { ...tile, title: 'Break Snoozed', badge: eye.snoozed, badgeTone: 'red' };
  return { ...tile, title: 'Eye Break', badge: eye.title };
}

// `count` is null where the banners could not be read.
function notificationsBadge(count) {
  if (count === null) return { badge: '?' };
  return count > 0 ? { badge: count, badgeTone: 'red' } : {};
}

const tiles = ({ eye, mic, notifications, lists, appearance }) => [
  ...lists.map((list) => windowTile(list, appearance)),
  {
    id: 'all_windows',
    pane: 'all_windows',
    key: 'a',
    title: 'All Windows',
    symbol: SYMBOL['macwindow.on.rectangle'],
  },
  eyeBreakTile(eye),
  {
    id: 'mic_mute',
    actionId: 'mic_mute',
    key: 'm',
    title: 'Microphone',
    sub: mic.device,
    badge: mic.muted ? 'muted' : 'live',
    symbol: SYMBOL[mic.muted ? 'mic.slash' : 'mic'],
  },
  {
    id: 'clear_notifications',
    actionId: 'clear_notifications',
    key: 'n',
    title: 'Clear Notifications',
    symbol: SYMBOL.bell,
    ...notificationsBadge(notifications),
  },
  { id: 'shortcuts', pane: 'shortcuts', key: '/', title: 'Shortcuts', symbol: SYMBOL.keyboard },
];

module.exports = { tiles };
