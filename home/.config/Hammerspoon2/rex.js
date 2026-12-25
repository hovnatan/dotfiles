// Shared Rex facts: its bundle id, its CLI and what that writes, and the grammar of its
// window titles.
const BUNDLE_ID = 'com.superlogical.rex';

// Its exit code with no server running.
const NO_SERVER = 4;

// The rex command with `args`, as run.js takes it: [path, args]. No server is started, as
// Hammerspoon's child, and one asked has 5 seconds to answer.
function command(...args) {
  const app = hs.application.pathForBundleID(BUNDLE_ID);
  if (!app) throw new Error(`macOS knows no app ${BUNDLE_ID}: see Brewfile`);
  const path = `${app.replace(/\/$/, '')}/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex`;
  return [path, ['--autostart=false', '--timeout', '5s', ...args]];
}

// The list under `key` in what `label`, a command with --json, wrote.
function listIn(label, out, key) {
  let list;
  try {
    list = JSON.parse(out)?.[key];
  } catch {
    // Not JSON: said below, with what was written.
  }
  if (!Array.isArray(list)) throw new Error(`${label} wrote no ${key}: ${out.slice(0, 120)}`);
  return list;
}

// The hosts in what `rex hosts --json` wrote, each { label, endpoints }.
function hostsIn(out) {
  return listIn('rex hosts', out, 'hosts').map((entry) => {
    const host = entry?.host;
    if (typeof host?.label !== 'string' || !Array.isArray(host.endpoints)) {
      throw new Error(`rex hosts lists a host with no label or endpoints: ${JSON.stringify(entry)}`);
    }
    return host;
  });
}

// The label of the session a window shows, null for a window that shows none. Rex (1.0.0)
// titles a session's window "<focused tab's title> - <session label>", so a label holding
// " - " comes back as its last part, and a tab titled "Settings" hides its session:
//   "fish: ~/work - a.b - dotfiles" -> "dotfiles"
//   "Settings - Panes"              -> null (the app's settings window)
//   "Rex Diagnostics"               -> null
function sessionOfTitle(title) {
  const [, tab, session] = title.match(/^(.*) - (.+)$/s) ?? [];
  return session === undefined || tab === 'Settings' || !session.trim() ? null : session;
}

module.exports = { BUNDLE_ID, NO_SERVER, command, listIn, hostsIn, sessionOfTitle };
