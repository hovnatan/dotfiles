// Shared Chrome facts and mechanism: its bundle id, the argv contract for handing it a
// command line, its profiles' names, and the grammar of its window titles.
const { must } = require('./run.js');

const BUNDLE_ID = 'com.google.Chrome';
const LOCAL_STATE = `${hs.fs.homeDirectory()}/Library/Application Support/Google/Chrome/Local State`;

// Hand Chrome a URL, starting it or reaching the running one, and bring it forward:
//   open({ profile: 'Profile 1', url: 'https://x' })
//     -> open -nb com.google.Chrome --args --profile-directory=Profile 1 https://x
// With no profile Chrome picks the one it used last.
//
// `open -n` reaches a running Chrome through a short-lived second instance, which is what
// makes Chrome's switches work on an already-open browser. macOS then activates that
// instance rather than Chrome, so Chrome is activated again once the handoff is done.
//
// An empty environment: `open` hands its own to an app it starts, so a Chrome started here
// would carry Hammerspoon's. With none, launchd fills in what a Dock launch gets.
async function open({ profile, url }) {
  if (!url) throw new Error('chrome.open: pass the url to open');
  const args = ['-nb', BUNDLE_ID, '--args', ...(profile ? [`--profile-directory=${profile}`] : []), url];
  await must('/usr/bin/open', args, { label: 'open', timeout: 30, environment: {} });
  hs.timer.doAfter(0.2, () => hs.application.matchingBundleID(BUNDLE_ID)?.activate(false));
}

// The name inside a decorated title ("Person (name)" -> "name"), else the title itself.
const profileShortName = (title) => title.match(/^.*? \((.+)\)$/)?.[1] ?? title;

let profiles = { stamp: null, byDir: new Map() };

function readProfiles() {
  const byDir = new Map();
  const cache = JSON.parse(hs.fs.read(LOCAL_STATE))?.profile?.info_cache ?? {};
  for (const [dir, info] of Object.entries(cache)) {
    // A signed 32-bit ARGB; the frame and profile_highlight_color are tints of it.
    const argb = info.profile_color_seed;
    if (argb !== undefined && !Number.isInteger(argb)) {
      throw new Error(`chrome: profile ${dir} has a profile_color_seed of ${argb}, no integer`);
    }
    const color = argb === undefined ? null : `#${(argb & 0xffffff).toString(16).padStart(6, '0')}`;
    byDir.set(dir, { dir, name: info.name, color });
  }
  return byDir;
}

// The profile that a window title's profile suffix names: { dir: 'Profile 1', color:
// '#0b57d0' }, the color null for a profile left on the default theme. Null for a suffix
// that names no profile Chrome records (Incognito, a guest). Local State is decoded again
// only once Chrome has rewritten it: each HUD opening would otherwise pay for it.
function profileOfTitle(title) {
  const file = hs.fs.exists(LOCAL_STATE) ? hs.fs.attributes(LOCAL_STATE) : null;
  const stamp = file && `${file.inode}:${file.modificationDate}:${file.size}`;
  if (stamp !== profiles.stamp) profiles = { stamp, byDir: file ? readProfiles() : new Map() };
  for (const { dir, name, color } of profiles.byDir.values()) {
    if (name && (title === name || title.endsWith(` (${name})`))) return { dir, color };
  }
  return null;
}

// Chrome's accessible title names the tab group of the tab in front, between the page's
// title and what it says of the tab's state; the last such marker is Chrome's:
//   "Meet - Part of group gsuite - Audio playing" -> "Meet - Audio playing"
function dropTabGroup(tab) {
  const [, before, after] = tab.match(/^(.*) - Part of group (.*)$/s) ?? [];
  if (before === undefined) return tab;
  const rest = after.indexOf(' - ');
  return rest === -1 ? before : before + after.slice(rest);
}

function splitProfile(title) {
  const named = title.match(/^(.*) - Google Chrome - (.*?)$/s);
  if (named) return { tab: named[1], profile: named[2] || null };
  const incognito = title.match(/^(.*) - Google Chrome \(Incognito\)$/s);
  if (incognito) return { tab: incognito[1], profile: 'Incognito' };
  const plain = title.match(/^(.*) - Google Chrome$/s);
  return plain ? { tab: plain[1], profile: null } : null;
}

const MEDIA_ALERT =
  /^(.+) - (?:Camera and microphone recording|Camera recording|Microphone recording|Audio playing)( - Pinned)?$/s;

// Split a Chrome window title into the window's name, or its tab's title where it has
// none, and its raw profile suffix (or null):
//   "Docs - Google Chrome - Alice (a@work.io)"               -> "Docs", "Alice (a@work.io)"
//   "New Tab - Google Chrome (Incognito)"                    -> "New Tab", "Incognito"
//   "Docs - Part of group ops - Google Chrome"               -> "Docs", null
//   "Meet - Camera and microphone recording - Google Chrome" -> "Meet", null
function parseWindowTitle(title) {
  const split = splitProfile(title);
  if (!split) return { title, profile: null };
  return { title: dropTabGroup(split.tab).replace(MEDIA_ALERT, '$1$2'), profile: split.profile };
}

module.exports = { BUNDLE_ID, open, profileShortName, profileOfTitle, parseWindowTitle };
