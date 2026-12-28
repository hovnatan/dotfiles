// What the HUD's page is given to render: the Rail, a Pane for each Tile that has one, the
// keys that run an action whatever Tile is active, and the icons it does not hold yet.
//
//   const { payload, frontPane } = build({ app: { bundle, name }, windows: windows.all() })
//   sent(payload.icons)     once the page has them
const chrome = require('./chrome.js');
const clearNotifications = require('./clear_notifications.js');
const eyeBreaks = require('./eye_breaks.js');
const micMute = require('./mic_mute.js');
const rail = require('./hud_rail.js');
const rex = require('./rex.js');
const rows = require('./hud_rows.js');
const shortcuts = require('./shortcuts.js');
const symbols = require('./hud_symbols.js');
const theme = require('./ui_theme.js');
const windows = require('./windows.js');
const { key: iconKey } = require('./hud_icons.js');

// Apps whose windows have a Tile and Pane of their own whatever app is in front. Any other
// app in front gets "app_windows", keyed w.
const PINNED = [
  { pane: 'rex_windows', bundle: rex.BUNDLE_ID, key: 'r', name: 'Rex' },
  { pane: 'chrome_windows', bundle: chrome.BUNDLE_ID, key: 'c', name: 'Chrome' },
];

const actionKeys = (eye) => ({ ...(eye.stopped ? {} : { e: 'eye_break_due' }), t: 'night_shift' });

// Panes whose rows bring a window forward, by the row's id.
const WINDOW_PANES = new Set(['app_windows', 'all_windows', ...PINNED.map(({ pane }) => pane)]);

// The row a list opens on: the one before the current window, which a pick most often
// wants; the first where there is no other, or no current window to be before.
const previousRow = (list) => (windows.leadsWithCurrent(list) && list.length >= 2 ? 1 : 0);

function create({ log, icons, sessions }) {
  const held = new Map(); // the icons the page has

  function notificationCount() {
    try {
      return clearNotifications.bannersIfRunning()?.length ?? 0;
    } catch (err) {
      log(`the notification banners could not be read: ${err.message}`);
      return null;
    }
  }

  // The windows of the app in front first, then those of each pinned app.
  function listsFor(app, all) {
    const pinned = PINNED.map((pin) => ({ ...pin, windows: windows.ofApp(pin.bundle, all) }));
    const front = pinned.find(({ bundle }) => bundle === app?.bundle) ?? {
      pane: 'app_windows',
      key: 'w',
      name: app?.name ?? 'Current app',
      bundle: app?.bundle,
      windows: app ? windows.ofApp(app.bundle, all) : [],
    };
    return [front, ...pinned.filter((pin) => pin !== front)];
  }

  function newIcons(bundles, appearance) {
    const wanted = { ...symbols.urls };
    for (const bundle of bundles) {
      const url = icons.icon(appearance, bundle);
      if (url) wanted[iconKey(appearance, bundle)] = url;
      else wanted[iconKey('fallback', bundle)] = icons.fallback(bundle);
    }
    return Object.fromEntries(Object.entries(wanted).filter(([key, url]) => url && held.get(key) !== url));
  }

  function build({ app, windows: all }) {
    const appearance = theme.appearance();
    const eye = eyeBreaks.status();
    const lists = listsFor(app, all);
    const [front] = lists;
    const byId = rows.build(all, appearance, sessions);
    const pane = (name, empty, list) => ({
      kind: 'list',
      searchTitle: name,
      empty,
      selected: previousRow(list),
      rows: list.map(({ id }) => byId.get(id)),
    });
    const groups = shortcuts.list();
    const count = groups.reduce((sum, { items }) => sum + items.length, 0);
    const panes = {
      all_windows: pane('All Windows', 'No windows', all),
      eye_breaks: {
        kind: 'list',
        searchTitle: 'Eye Break',
        footer: eye.lastIdleLine,
        selected: 0,
        rows: eye.rows,
      },
      shortcuts: { kind: 'shortcuts', title: 'Hammerspoon Shortcuts', hint: `${count} active`, groups },
    };
    for (const list of lists) {
      panes[list.pane] = pane(`${list.name} Windows`, `No ${list.name} windows`, list.windows);
    }
    const bundles = new Set([...lists.map(({ bundle }) => bundle), ...all.map((win) => win.appBundleId)]);
    const payload = {
      rail: rail.tiles({ eye, mic: micMute.status(), notifications: notificationCount(), lists, appearance }),
      panes,
      keys: actionKeys(eye),
      activePane: front.windows.length >= 2 ? front.pane : 'all_windows',
      icons: newIcons([...bundles].filter(Boolean), appearance),
      colors: theme.palette(appearance),
      sizes: theme.hud.sizes,
    };
    return { payload, frontPane: front.pane };
  }

  return {
    build,
    sent(urls) {
      for (const [key, url] of Object.entries(urls)) held.set(key, url);
    },
  };
}

module.exports = { create, PINNED, WINDOW_PANES };
