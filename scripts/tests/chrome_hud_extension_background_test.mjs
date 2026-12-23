// chrome_extensions/hud/background.js over a fake chrome, fetch and timers:
// what it sends, which failures it retries and which it lets out. Runs under
// Node from scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import { finish, loadHudModule, test } from './node_runner.js';

const timers = [];
globalThis.setTimeout = (fn, ms) => {
  const timer = { fn, ms };
  timers.push(timer);
  return timer;
};
globalThis.clearTimeout = (timer) => {
  if (timers.includes(timer)) {
    timers.splice(timers.indexOf(timer), 1);
  }
};
const settle = () => new Promise((resolve) => setImmediate(resolve));
// Fires each timer in turn, those it sets off included, and gives their delays.
async function runTimers() {
  const delays = [];
  while (timers.length > 0) {
    const timer = timers.shift();
    delays.push(timer.ms);
    timer.fn();
    await settle();
  }
  return delays;
}

const unhandled = [];
process.on('unhandledRejection', (err) => unhandled.push(err));

// Any chrome.<area>.on<Event> is an event the test can fire.
function area(methods = {}) {
  const events = {};
  return new Proxy(methods, {
    get(target, key) {
      if (key in target || !String(key).startsWith('on')) {
        return target[key];
      }
      events[key] ??= {
        listeners: [],
        addListener(fn) {
          this.listeners.push(fn);
        },
        fire(...args) {
          for (const fn of this.listeners) fn(...args);
        },
      };
      return events[key];
    },
  });
}

let getAllWindows = async () => [{ id: 1, type: 'normal', state: 'normal', focused: true, tabs: [] }];
globalThis.chrome = {
  runtime: area(),
  tabs: area(),
  windows: area({ getAll: () => getAllWindows() }),
  alarms: area({ get: async () => undefined, create: async () => {} }),
  storage: {
    local: { get: async () => ({ profileKey: 'prof-test' }), set: async () => {} },
    session: area({ get: async (defaults) => defaults }),
  },
  action: { setBadgeText: async () => {}, setBadgeBackgroundColor: async () => {}, setTitle: async () => {} },
};

const requests = [];
let answer = async () => ({ ok: true, json: async () => ({}) });
globalThis.fetch = (url, init) => {
  requests.push({ url, body: JSON.parse(init.body) });
  return answer();
};

const { ADDRESS } = await loadHudModule('hammerspoon.mjs');
const { SNAPSHOT_PATH } = await loadHudModule('snapshot.mjs');
await loadHudModule('background.js');
await settle();

await test('a tab event sends one snapshot after the debounce', async () => {
  chrome.tabs.onCreated.fire({});
  chrome.tabs.onActivated.fire({});
  assert.deepEqual(await runTimers(), [50]);
  assert.equal(requests.length, 1);
  assert.equal(requests[0].url, ADDRESS + SNAPSHOT_PATH);
  assert.equal(requests[0].body.profileKey, 'prof-test');
  assert.deepEqual(
    requests[0].body.windows.map((w) => w.id),
    [1],
  );
});

await test('an unreachable Hammerspoon is tried again after 2 s and 5 s, then left to the next event', async () => {
  requests.length = 0;
  answer = async () => {
    throw new TypeError('Failed to fetch');
  };
  chrome.tabs.onCreated.fire({});
  assert.deepEqual(await runTimers(), [50, 2000, 5000]);
  assert.equal(requests.length, 3);
  assert.deepEqual(unhandled, []);
});

await test('a snapshot that cannot be built is an error, not a retry, and the next event still sends', async () => {
  requests.length = 0;
  answer = async () => ({ ok: true, json: async () => ({}) });
  const working = getAllWindows;
  getAllWindows = async () => {
    throw new Error('windows unavailable');
  };
  chrome.tabs.onCreated.fire({});
  assert.deepEqual(await runTimers(), [50]);
  assert.equal(requests.length, 0);
  assert.equal(unhandled.length, 1);
  assert.match(String(unhandled[0]), /windows unavailable/);

  getAllWindows = working;
  chrome.tabs.onCreated.fire({});
  assert.deepEqual(await runTimers(), [50]);
  assert.equal(requests.length, 1);
});

finish();
