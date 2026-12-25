// The HUD's window Rows, from windows.js's list. What a title says beside the title goes to
// its own place:
//   Chrome   " - Google Chrome - <profile>" into an Emblem on the icon; media alerts go
//   Ghostty  a leading bell into a trailing symbol, "(<machine>) " into an Emblem where the
//            machine has a color, else a tag; "[<session>]" unwrapped
//   Rex      "<tab's title> - <session>" down to the session, marked with its machine as a
//            Ghostty window is (rex_sessions.js)
//   Slack    " - Slack" goes
//   Zathura  the document's folders go
//
// A machine's color is this Mac's to give, in local_config.js's machine_colors, and so is a
// Chrome profile's Emblem, in chrome_profile_emblems: Chrome's own list of its profiles is
// other apps' to read only with a permission that opens all of Chrome's data to them.
const chrome = require('./chrome.js');
const chromeTitles = require('./chrome_titles.js');
const config = require('./local_config.js');
const ghostty = require('./ghostty.js');
const icons = require('./hud_icons.js');
const rex = require('./rex.js');
const symbols = require('./hud_symbols.js');
const theme = require('./ui_theme.js');

const SLACK = 'com.tinyspeck.slackmacgap';
// What scripts/macos/build_zathura_app.sh gives the viewer helper.
const ZATHURA_VIEWER = 'com.hovnatan.zathura.viewer';

const emblem = (text, color) => ({ text, color, ink: theme.inkOn(color) });

const { statusSymbolPt, sizes } = theme.hud;
const BELL = { symbol: symbols.draw('row-symbol:', 'bell.fill', statusSymbolPt, sizes['row-status']), text: 'bell' };

const machineEmblems = new Map(
  Object.entries(config.machine_colors ?? {}).map(([machine, color]) => [machine, emblem(machine, color)]),
);

const profileEmblems = new Map(
  Object.entries(config.chrome_profile_emblems ?? {}).map(([name, { text, color }]) => {
    if (!text) throw new Error(`local_config: chrome_profile_emblems has no text for ${name}`);
    return [name, emblem(text, color)];
  }),
);

// Of a title's profile suffix; a profile given none (Incognito, a guest) has its name, gray.
function profileEmblem(profile) {
  const name = chrome.profileShortName(profile);
  return profileEmblems.get(name) ?? emblem(name, theme.pill.fills.muted);
}

// The Emblem of the one machine; a tag for one with no color, or for several.
function machineMark(machines) {
  const mark = machines.length === 1 ? machineEmblems.get(machines[0]) : null;
  if (mark) return { emblem: mark };
  return machines.length > 0 ? { tags: [{ text: machines.join(' / ') }] } : {};
}

function chromeRow({ id }, described) {
  const { title, profile } = described.get(id);
  return profile ? { title, emblem: profileEmblem(profile) } : { title };
}

function ghosttyRow(win) {
  const { title, machine, bell } = ghostty.parseWindowTitle(win.title);
  return { title, ...machineMark(machine ? [machine] : []), ...(bell ? { status: BELL } : {}) };
}

function rexRow(win, sessions) {
  const session = rex.sessionOfTitle(win.title);
  return session ? { title: session, ...machineMark(sessions.machines(session)) } : {};
}

// The Rows of `windows`, by window id; `sessions` is rex_sessions.js's.
function build(windows, appearance, sessions) {
  const described = chromeTitles.describe(windows);
  const parts = {
    [chrome.BUNDLE_ID]: (win) => chromeRow(win, described),
    [ghostty.BUNDLE_ID]: ghosttyRow,
    [rex.BUNDLE_ID]: (win) => rexRow(win, sessions),
    [SLACK]: ({ title }) => ({ title: title.replace(/^(.+) - Slack$/s, '$1') }),
    [ZATHURA_VIEWER]: ({ title }) => ({ title: title.replace(/^[/~].*\/([^/]+)$/s, '$1') }),
  };
  return new Map(
    windows.map((win) => {
      const { id, appName, appBundleId: bundle, isMinimized } = win;
      const row = { title: win.title, tags: [], ...parts[bundle]?.(win) };
      const shown = {
        ...row,
        id: String(id),
        title: row.title || appName || '(untitled)',
        detail: isMinimized ? 'minimized' : '',
        app: appName,
        ...icons.refs(appearance, bundle),
      };
      return [id, shown];
    }),
  );
}

module.exports = { build };
