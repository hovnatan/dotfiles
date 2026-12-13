import { buildSnapshot, ENDPOINT } from './snapshot.mjs';

const ALARM_NAME = 'hud-tab-groups-sync';
const SYNC_PERIOD_MINUTES = 1;
const DEBOUNCE_MS = 50;
const FETCH_TIMEOUT_MS = 2000;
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
    const existing = await chrome.alarms.get(ALARM_NAME);
    if (!existing) {
      await chrome.alarms.create(ALARM_NAME, { periodInMinutes: SYNC_PERIOD_MINUTES });
    }
  } catch {
    // Transient service-worker teardown; next wake will re-check.
  }
}

async function pushSnapshot() {
  const [profileKey, windows, tabGroups] = await Promise.all([
    getProfileKey(),
    chrome.windows.getAll({ populate: true, windowTypes: ['normal'] }),
    chrome.tabGroups.query({}),
  ]);
  const body = JSON.stringify(buildSnapshot(profileKey, windows, tabGroups));
  // No Hammerspoon listening, or one reloading: flush() tries again.
  try {
    const response = await fetch(ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body,
      signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
    });
    return response.ok;
  } catch {
    return false;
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
  if (
    changeInfo.groupId !== undefined ||
    changeInfo.pinned !== undefined ||
    changeInfo.audible !== undefined ||
    (tab.active && changeInfo.title !== undefined)
  ) {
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
  chrome.tabGroups.onCreated,
  chrome.tabGroups.onRemoved,
  chrome.tabGroups.onUpdated,
  chrome.tabGroups.onMoved,
  chrome.windows.onCreated,
  chrome.windows.onRemoved,
  chrome.windows.onFocusChanged,
  chrome.windows.onBoundsChanged,
]) {
  event.addListener(() => scheduleSync());
}

void ensureAlarm();
