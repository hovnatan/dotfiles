// The wire contract with home/.hammerspoon/chrome_tabs.lua, which has the same
// endpoint and fields: scripts/tests/chrome_hud_extension_test.mjs holds the
// two together.
export const ENDPOINT = 'http://127.0.0.1:47891/snapshot';
export const SNAPSHOT_VERSION = 3;

// Build the per-window summary Hammerspoon matches against windowd's Chrome
// windows. The HUD labels each window with the first of `groups`, its named tab
// groups in tab strip order (left to right), regardless of which tab is active.
function buildWindowSummary(win, groupTitlesById) {
  const tabs = [...win.tabs].sort((a, b) => a.index - b.index);
  const activeTab = tabs.find((tab) => tab.active);
  const summary = {
    id: win.id,
    incognito: Boolean(win.incognito),
    minimized: win.state === 'minimized',
    fullscreen: win.state === 'fullscreen',
    focused: Boolean(win.focused),
    activeTabTitle: activeTab?.title || '',
    activeTabAudible: Boolean(activeTab?.audible),
    anyTabAudible: tabs.some((tab) => tab.audible),
  };
  const activeTabGroup = groupTitlesById.get(activeTab?.groupId);
  if (activeTabGroup) {
    summary.activeTabGroup = activeTabGroup;
  }
  const groupIds = new Set(tabs.map((tab) => tab.groupId).filter((groupId) => groupTitlesById.has(groupId)));
  summary.groups = [...groupIds].map((groupId) => groupTitlesById.get(groupId));
  return summary;
}

export function buildSnapshot(profileKey, windows, tabGroups, sentAt = Date.now()) {
  // Named groups alone, so a lookup of an unnamed group's id, or of a tab in
  // no group, finds nothing.
  const groupTitlesById = new Map();
  for (const group of tabGroups) {
    const title = typeof group.title === 'string' ? group.title.trim() : '';
    if (title !== '') {
      groupTitlesById.set(group.id, title);
    }
  }

  const summaries = windows
    .filter((win) => win.type === undefined || win.type === 'normal')
    .map((win) => buildWindowSummary(win, groupTitlesById));

  return {
    version: SNAPSHOT_VERSION,
    profileKey,
    sentAt,
    windows: summaries,
  };
}
