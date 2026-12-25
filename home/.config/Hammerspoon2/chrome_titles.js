// The title and profile of each Chrome window, for the HUD. Chrome gives a window an empty
// title at times, for minutes on end (seen 2026-12-16, in full screen, cause unknown): one
// seen with a title before keeps that one.
const chrome = require('./chrome.js');

let lastSeen = new Map(); // window id -> { title, profile }

// The Chrome windows of `windows` (windows.js's all) by id. One no longer listed is
// forgotten.
function describe(windows) {
  const seen = new Map();
  const described = new Map();
  for (const { id, title, appName, appBundleId } of windows) {
    if (appBundleId !== chrome.BUNDLE_ID) continue;
    const known = title === '' || title === appName ? lastSeen.get(id) : chrome.parseWindowTitle(title);
    if (known) seen.set(id, known);
    described.set(id, known ?? { title, profile: null });
  }
  lastSeen = seen;
  return described;
}

module.exports = { describe };
