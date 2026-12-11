export const TAB_GROUP_ID_NONE = -1;

const NEW_WINDOW_GRACE_MS = 2000;
const RECENT_GROUP_WINDOW_MS = 500;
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

export function createRightmostTabMover(
  tabsApi,
  {
    now = () => Date.now(),
    sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
    onError = (err) => console.error('New Tabs: move tab failed:', err),
  } = {},
) {
  let queue = Promise.resolve();
  const newWindowDeadlines = new Map();
  const recentTabDeadlines = new Map();

  async function moveToEnd(tab) {
    const tabs = await tabsApi.query({ windowId: tab.windowId });
    let current = tabs.find((candidate) => candidate.id === tab.id);
    if (!current || current.pinned) {
      return false;
    }
    let changed = false;
    if (current.index < tabs.length - 1) {
      current = await tabsApi.move(tab.id, { index: -1 });
      changed = true;
    }
    // A last tab that is still grouped closes a trailing group, and ungrouping
    // the last tab of a group leaves it in place.
    if (isGrouped(current)) {
      await tabsApi.ungroup(tab.id);
      changed = true;
    }
    return changed;
  }

  async function tryMove(tab) {
    for (let attempt = 0; ; attempt += 1) {
      try {
        return await moveToEnd(tab);
      } catch (err) {
        const msg = String(err);
        if (MISSING_TARGET_RE.test(msg)) {
          return false;
        }
        if (!EDIT_LOCK_RE.test(msg) || attempt >= EDIT_LOCK_RETRY_DELAYS_MS.length) {
          onError(err);
          return false;
        }
        await sleep(EDIT_LOCK_RETRY_DELAYS_MS[attempt]);
      }
    }
  }

  function enqueue(tab) {
    // Serialize moves so rapid multi-tab opens land at the rightmost edge in
    // creation order instead of racing each other.
    queue = queue.then(() => tryMove(tab));
    return queue;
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
    const currentTime = now();
    if (tab.openerTabId === undefined || currentTime < (newWindowDeadlines.get(tab.windowId) ?? 0)) {
      return false;
    }
    dropExpired(recentTabDeadlines, currentTime);
    recentTabDeadlines.set(tab.id, currentTime + RECENT_GROUP_WINDOW_MS);
    return enqueue(tab);
  }

  // Chrome can assign a newly opened tab to its opener's group just after
  // onCreated fires; catch that within RECENT_GROUP_WINDOW_MS without undoing
  // a user dragging a tab into a group later.
  async function handleUpdated(tabId, changeInfo, tab) {
    if (changeInfo.groupId === undefined || changeInfo.groupId === TAB_GROUP_ID_NONE) {
      return false;
    }
    const deadline = recentTabDeadlines.get(tabId);
    recentTabDeadlines.delete(tabId);
    if (deadline === undefined || now() >= deadline) {
      return false;
    }
    return enqueue(tab);
  }

  return { handleWindowCreated, handleCreated, handleUpdated };
}
