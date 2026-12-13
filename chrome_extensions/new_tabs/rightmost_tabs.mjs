export const TAB_GROUP_ID_NONE = -1;

const NEW_WINDOW_GRACE_MS = 2000;
const EDIT_LOCK_RETRY_DELAYS_MS = [50, 150, 300];

const EDIT_LOCK_RE = /tabs cannot be edited right now/i;
const MISSING_TARGET_RE = /no tab with id|no window with id/i;

export function isGrouped(tab) {
  return tab.groupId !== undefined && tab.groupId !== TAB_GROUP_ID_NONE;
}

function dropExpired(deadlines, currentTime) {
  for (const [id, deadline] of deadlines) {
    if (deadline <= currentTime) {
      deadlines.delete(id);
    }
  }
}

const describe = (created) => `tab ${created.id} (window ${created.windowId}, opener ${created.openerTabId})`;

export function createRightmostTabMover(
  tabsApi,
  {
    now = () => Date.now(),
    sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
    onError = (err) => console.error('New Tabs: move tab failed:', err),
    onAction = () => {},
  } = {},
) {
  let queue = Promise.resolve();
  const newWindowDeadlines = new Map();

  // `created` is the tab as onCreated gave it.
  async function moveToEnd(created) {
    const tabs = await tabsApi.query({ windowId: created.windowId });
    let current = tabs.find((candidate) => candidate.id === created.id);
    if (!current || current.pinned) {
      return false;
    }
    // A link-opened tab or a duplicate is created in its opener's group. A
    // group the tab got after that is one Chrome built for it: the tabs of a
    // saved group opened from the bookmarks bar are created loose, with the tab
    // in front as their opener, and grouped a moment later.
    if (current.groupId !== created.groupId) {
      onAction(`${describe(created)}: left alone, its group went from ${created.groupId} to ${current.groupId}`);
      return false;
    }
    const moved = current.index < tabs.length - 1;
    if (moved) {
      current = await tabsApi.move(created.id, { index: -1 });
    }
    // A last tab that is still grouped closes a trailing group, and ungrouping
    // the last tab of a group leaves it in place.
    if (isGrouped(current)) {
      await tabsApi.ungroup(created.id);
    }
    if (!moved && !isGrouped(created)) {
      return false;
    }
    const out = isGrouped(created) ? `, taken out of group ${created.groupId}` : '';
    onAction(`${describe(created)}: ${moved ? 'moved to' : 'already at'} the rightmost edge${out}`);
    return true;
  }

  async function tryMove(created) {
    for (let attempt = 0; ; attempt += 1) {
      try {
        return await moveToEnd(created);
      } catch (err) {
        const msg = String(err);
        if (MISSING_TARGET_RE.test(msg)) {
          return false;
        }
        if (!EDIT_LOCK_RE.test(msg) || attempt >= EDIT_LOCK_RETRY_DELAYS_MS.length) {
          onError(err);
          onAction(`${describe(created)}: move failed: ${msg}`);
          return false;
        }
        await sleep(EDIT_LOCK_RETRY_DELAYS_MS[attempt]);
      }
    }
  }

  function handleWindowCreated(win) {
    const currentTime = now();
    dropExpired(newWindowDeadlines, currentTime);
    newWindowDeadlines.set(win.id, currentTime + NEW_WINDOW_GRACE_MS);
  }

  // Only a tab opened from another tab (a link, a duplicate) has an opener;
  // one Chrome reopens into its old window has none. A window Chrome restores
  // does bring tabs with openers, so a new window's first tabs are left alone.
  async function handleCreated(tab) {
    if (tab.openerTabId === undefined || now() < (newWindowDeadlines.get(tab.windowId) ?? 0)) {
      return false;
    }
    const created = { id: tab.id, windowId: tab.windowId, openerTabId: tab.openerTabId, groupId: tab.groupId };
    // Serialize moves so rapid multi-tab opens land at the rightmost edge in
    // creation order instead of racing each other.
    queue = queue.then(() => tryMove(created));
    return queue;
  }

  return { handleWindowCreated, handleCreated };
}
