import { createRightmostTabMover } from './rightmost_tabs.mjs';

const tabMover = createRightmostTabMover(chrome.tabs);
chrome.windows.onCreated.addListener((win) => tabMover.handleWindowCreated(win));
chrome.tabs.onCreated.addListener((tab) => void tabMover.handleCreated(tab));
chrome.tabs.onUpdated.addListener((tabId, changeInfo, tab) => void tabMover.handleUpdated(tabId, changeInfo, tab));
