import { createRightmostTabMover } from './rightmost_tabs.mjs';
import { groupedMessage, notifyGroupChange } from './tab_grouped.mjs';

chrome.runtime.onMessage.addListener((_message, sender, sendResponse) => {
  sendResponse(groupedMessage(sender.tab));
});
chrome.tabs.onUpdated.addListener((tabId, changeInfo) => void notifyGroupChange(chrome.tabs, tabId, changeInfo));

const tabMover = createRightmostTabMover(chrome.tabs);
chrome.windows.onCreated.addListener((win) => tabMover.handleWindowCreated(win));
chrome.tabs.onCreated.addListener((tab) => void tabMover.handleCreated(tab));
chrome.tabs.onUpdated.addListener((tabId, changeInfo, tab) => void tabMover.handleUpdated(tabId, changeInfo, tab));
