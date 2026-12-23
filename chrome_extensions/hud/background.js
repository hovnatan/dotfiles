import { createButton } from './button.mjs';
import { HammerspoonUnreachableError, post } from './hammerspoon.mjs';
import { createSession } from './session.mjs';
import { buildSnapshot, SNAPSHOT_PATH } from './snapshot.mjs';
import { createWindowNames } from './window_names.mjs';
import { createWindowSets } from './window_sets.mjs';

const ALARM_NAME = 'hud-sync';
const OLD_ALARM_NAME = 'hud-tab-groups-sync';
const SYNC_PERIOD_MINUTES = 1;
const DEBOUNCE_MS = 50;
const NAMES_DELAY_MS = 1000;
const RETRY_DELAYS_MS = [2000, 5000];

let debounceTimer = null;
let retryTimer = null;
let retryIndex = 0;
let inFlight = false;
let dirty = false;

async function getProfileKey() {
  const { profileKey } = await chrome.storage.local.get('profileKey');
  if (typeof profileKey === 'string' && profileKey !== '') {
    return profileKey;
  }
  const key = crypto.randomUUID();
  await chrome.storage.local.set({ profileKey: key });
  return key;
}

async function ensureAlarm() {
  try {
    await chrome.alarms.clear(OLD_ALARM_NAME);
    const existing = await chrome.alarms.get(ALARM_NAME);
    if (!existing) {
      await chrome.alarms.create(ALARM_NAME, { periodInMinutes: SYNC_PERIOD_MINUTES });
    }
  } catch {
    // Transient service-worker teardown; next wake will re-check.
  }
}

async function pushSnapshot() {
  const [profileKey, windows] = await Promise.all([
    getProfileKey(),
    chrome.windows.getAll({ populate: true, windowTypes: ['normal'] }),
  ]);
  const snapshot = buildSnapshot(profileKey, windows);
  // No Hammerspoon listening, or one reloading: flush() tries again.
  try {
    await post(SNAPSHOT_PATH, snapshot);
    return true;
  } catch (err) {
    if (err instanceof HammerspoonUnreachableError) {
      return false;
    }
    throw err;
  }
}

// One push at a time. A change during a push goes through the debounce again
// once it lands, so a burst of events is a push per DEBOUNCE_MS at most; a
// failed push with nothing new behind it is tried again after each of
// RETRY_DELAYS_MS, then left to the next event or alarm.
async function flush() {
  debounceTimer = null;
  inFlight = true;
  dirty = false;
  let ok;
  try {
    ok = await pushSnapshot();
  } finally {
    inFlight = false;
  }
  if (dirty) {
    scheduleSync();
  } else if (ok) {
    retryIndex = 0;
  } else if (retryIndex < RETRY_DELAYS_MS.length) {
    retryTimer = setTimeout(() => {
      retryTimer = null;
      void flush();
    }, RETRY_DELAYS_MS[retryIndex]);
    retryIndex += 1;
  }
}

function scheduleSync() {
  clearTimeout(retryTimer);
  retryTimer = null;
  retryIndex = 0;
  if (inFlight) {
    dirty = true;
  } else if (debounceTimer === null) {
    debounceTimer = setTimeout(() => void flush(), DEBOUNCE_MS);
  }
}

chrome.alarms.onAlarm.addListener((alarm) => {
  if (alarm.name === ALARM_NAME) {
    scheduleSync();
  }
});

chrome.tabs.onUpdated.addListener((_tabId, changeInfo, tab) => {
  if (changeInfo.audible !== undefined || (tab.active && changeInfo.title !== undefined)) {
    scheduleSync();
  }
});

for (const event of [
  chrome.runtime.onInstalled,
  chrome.runtime.onStartup,
  chrome.tabs.onCreated,
  chrome.tabs.onRemoved,
  chrome.tabs.onActivated,
  chrome.tabs.onMoved,
  chrome.tabs.onAttached,
  chrome.tabs.onDetached,
  chrome.tabs.onReplaced,
  chrome.windows.onCreated,
  chrome.windows.onRemoved,
  chrome.windows.onFocusChanged,
  chrome.windows.onBoundsChanged,
]) {
  event.addListener(() => scheduleSync());
}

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
// has the name it had, and when the popup does. Nobody asked for this read, so
// where no Hammerspoon answers it is a warning, and the names stay as known.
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

// What popup.js asks for, by the message's type.
const REQUESTS = {
  load: ({ setId, windowId }) => windowSets.load(setId, windowId),
  open: ({ setId }) => windowSets.open(setId),
  save: ({ windowId, name }) => windowSets.save(windowId, name),
};

// The answer says only that it has ended; an error is kept (session.mjs).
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

void ensureAlarm();
