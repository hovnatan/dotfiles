import { logAction } from './action_log.mjs';
import { createRightmostTabMover } from './rightmost_tabs.mjs';
import { groupedMessage, notifyGroupChange } from './tab_grouped.mjs';

chrome.runtime.onMessage.addListener((_message, sender, sendResponse) => {
  sendResponse(groupedMessage(sender.tab));
});
chrome.tabs.onUpdated.addListener((tabId, changeInfo) => void notifyGroupChange(chrome.tabs, tabId, changeInfo));

const tabMover = createRightmostTabMover(chrome.tabs, { onAction: (message) => void logAction(message) });
chrome.windows.onCreated.addListener((win) => tabMover.handleWindowCreated(win));
chrome.tabs.onCreated.addListener((tab) => void tabMover.handleCreated(tab));
