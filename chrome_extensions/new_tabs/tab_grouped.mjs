import { isGrouped } from './rightmost_tabs.mjs';

const NO_RECEIVER_RE = /receiving end does not exist/i;

// What open_links_in_new_tab.js is told about its tab: the reply to a frame
// that asks, and the same message when the tab joins or leaves a group.
export function groupedMessage(tabOrChange) {
  return { grouped: isGrouped(tabOrChange) };
}

export async function notifyGroupChange(tabsApi, tabId, changeInfo) {
  if (changeInfo.groupId === undefined) {
    return;
  }
  try {
    await tabsApi.sendMessage(tabId, groupedMessage(changeInfo));
  } catch (err) {
    // A tab with no content script in it: a chrome:// page, one not loaded yet.
    if (!NO_RECEIVER_RE.test(String(err))) {
      throw err;
    }
  }
}
