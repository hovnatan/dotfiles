// The wire contract with home/.hammerspoon/chrome_tabs.lua, which has the same
// endpoint and fields: scripts/tests/chrome_hud_extension_test.mjs holds the
// two together.
export const SNAPSHOT_PATH = '/snapshot';
export const SNAPSHOT_VERSION = 4;

// Build the per-window summary Hammerspoon matches against windowd's Chrome
// windows.
function buildWindowSummary(win) {
  const activeTab = win.tabs.find((tab) => tab.active);
  return {
    id: win.id,
    incognito: Boolean(win.incognito),
    minimized: win.state === 'minimized',
    fullscreen: win.state === 'fullscreen',
    focused: Boolean(win.focused),
    activeTabTitle: activeTab?.title || '',
    activeTabAudible: Boolean(activeTab?.audible),
    anyTabAudible: win.tabs.some((tab) => tab.audible),
  };
}

export function buildSnapshot(profileKey, windows, sentAt = Date.now()) {
  return {
    version: SNAPSHOT_VERSION,
    profileKey,
    sentAt,
    windows: windows.map(buildWindowSummary),
  };
}
