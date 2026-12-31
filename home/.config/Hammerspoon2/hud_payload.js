// What the HUD's page is given to render: the Rail, a Pane for each Tile that has one, the
// keys that run an action whatever Tile is active, and the icons it does not hold yet.
//
//   const { payload, frontPane } = build({ app: { bundle, name }, windows: windows.all() })
//   sentPayload(payload)    once the page has it: what it keeps is left out of the next
//   sentIcons(urls)         once the page has icons that came apart from a payload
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

const PINNED = [
  { pane: 'rex_windows', bundle: rex.BUNDLE_ID, key: 'r', name: 'Rex' },
  { pane: 'chrome_windows', bundle: chrome.BUNDLE_ID, key: 'c', name: 'Chrome' },
];

const actionKeys = (eye) => ({ ...(eye.stopped ? {} : { e: 'eye_break_due' }), t: 'night_shift' });

const WINDOW_PANES = new Set(['app_windows', 'all_windows', ...PINNED.map(({ pane }) => pane)]);

const previousRow = (list) => (windows.leadsWithCurrent(list) && list.length >= 2 ? 1 : 0);

function create({ icons, sessions }) {
  const pageIcons = new Map();
  const pageParts = new Map();

  const unsent = (parts) =>
    Object.fromEntries(Object.entries(parts).filter(([name, part]) => pageParts.get(name) !== JSON.stringify(part)));

  function sentIcons(urls) {
    for (const [key, url] of Object.entries(urls)) pageIcons.set(key, url);
  }

  function sentPayload({ icons: urls, colors, sizes, panes: { shortcuts: keys } }) {
    sentIcons(urls);
    for (const [name, part] of Object.entries({ colors, sizes, shortcuts: keys })) {
      if (part) pageParts.set(name, JSON.stringify(part));
    }
  }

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
    return Object.fromEntries(Object.entries(wanted).filter(([key, url]) => url && pageIcons.get(key) !== url));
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
    const panes = {
      all_windows: pane('All Windows', 'No windows', all),
      eye_breaks: {
        kind: 'list',
        searchTitle: 'Eye Break',
        footer: eye.lastIdleLine,
        selected: 0,
        rows: eye.rows,
      },
      ...unsent({
        shortcuts: {
          kind: 'shortcuts',
          searchTitle: 'Shortcuts',
          opensInSearch: true,
          rows: shortcuts.list().map((shortcut) => ({ ...shortcut, disabled: true })),
        },
      }),
    };
    for (const list of lists) {
      panes[list.pane] = pane(`${list.name} Windows`, `No ${list.name} windows`, list.windows);
    }
    const bundles = new Set([...lists.map(({ bundle }) => bundle), ...all.map((win) => win.appBundleId)]);
    const payload = {
      rail: rail.tiles({
        eye,
        mic: micMute.status(),
        notifications: clearNotifications.count(),
        lists,
        appearance,
      }),
      panes,
      keys: actionKeys(eye),
      activePane: front.windows.length >= 2 ? front.pane : 'all_windows',
      icons: newIcons([...bundles].filter(Boolean), appearance),
      ...unsent({ colors: theme.palette(appearance), sizes: theme.hud.sizes }),
    };
    return { payload, frontPane: front.pane };
  }

  return { build, sentIcons, sentPayload };
}

module.exports = { create, PINNED, WINDOW_PANES };
