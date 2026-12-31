import { createButton } from './button.mjs';
import { HammerspoonUnreachableError } from './hammerspoon.mjs';
import { createSession } from './session.mjs';
import { createWindowNames } from './window_names.mjs';
import { createWindowSets } from './window_sets.mjs';

const NAMES_DELAY_MS = 1000;

const session = createSession(chrome.storage.session);
const windowNames = createWindowNames(session);
const windowSets = createWindowSets(chrome, windowNames);
const button = createButton(chrome, session);

void button.paintColor();
session.onChange(button.update);
chrome.tabs.onCreated.addListener((tab) => void button.paintNewTab(tab));
chrome.tabs.onAttached.addListener((id, { newWindowId }) => void button.paintTab({ id, windowId: newWindowId }));
chrome.tabs.onUpdated.addListener((_tabId, changeInfo, tab) => {
  if (changeInfo.status !== undefined) {
    void button.paintNewTab(tab);
  }
});

// The names are read when a window opens, since one Chrome restores or reopens
// has the name it had.
let namesTimer = null;
function readNamesSoon() {
  clearTimeout(namesTimer);
  namesTimer = setTimeout(async () => {
    try {
      await windowNames.read();
    } catch (err) {
      if (err instanceof HammerspoonUnreachableError) {
        console.warn('HUD Windows: window names not read:', err.message);
        return;
      }
      throw err;
    }
  }, NAMES_DELAY_MS);
}
chrome.runtime.onInstalled.addListener(readNamesSoon);
chrome.runtime.onStartup.addListener(readNamesSoon);
chrome.windows.onCreated.addListener(readNamesSoon, { windowTypes: ['normal'] });

const REQUESTS = {
  load: ({ setId, windowId }) => windowSets.load(setId, windowId),
  open: ({ setId }) => windowSets.open(setId),
  save: ({ windowId, name }) => windowSets.save(windowId, name),
};

chrome.runtime.onMessage.addListener((request, _sender, sendResponse) => {
  void (async () => {
    try {
      await REQUESTS[request.type](request);
    } catch (err) {
      console.error('HUD Windows:', err);
      await session.keepError(err.message);
    }
    sendResponse(true);
  })();
  return true;
});
