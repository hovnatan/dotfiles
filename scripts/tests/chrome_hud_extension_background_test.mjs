// chrome_extensions/hud/background.js over a fake chrome, fetch and timers:
// when it reads the window names, and which failures it lets out. Runs under
// Node from scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import { finish, loadModule, test } from './node_runner.js';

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

const warnings = [];
console.warn = (...args) => warnings.push(args.join(' '));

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

globalThis.chrome = {
  runtime: area(),
  tabs: area(),
  windows: area(),
  storage: {
    session: area({ get: async (defaults) => defaults }),
  },
  action: { setBadgeText: async () => {}, setBadgeBackgroundColor: async () => {}, setTitle: async () => {} },
};

const requests = [];
let answer;
globalThis.fetch = (url) => {
  requests.push(url);
  return answer();
};

const { ADDRESS } = await loadModule('chrome_extensions/hud', 'hammerspoon.mjs');
const { NAMES_PATH } = await loadModule('chrome_extensions/hud', 'window_names.mjs');
await loadModule('chrome_extensions/hud', 'background.js');
await settle();

await test('windows opening together have the names read once, a second later', async () => {
  answer = async () => ({ ok: false, status: 400, json: async () => ({ error: 'unsupported names version' }) });
  chrome.windows.onCreated.fire({});
  chrome.windows.onCreated.fire({});
  assert.deepEqual(await runTimers(), [1000]);
  assert.deepEqual(requests, [ADDRESS + NAMES_PATH]);
  assert.equal(unhandled.length, 1, 'a refusal is an error');
  assert.match(String(unhandled[0]), /unsupported names version/);
  assert.equal(warnings.length, 0);
});

await test('an unreachable Hammerspoon is a warning', async () => {
  unhandled.length = 0;
  answer = async () => {
    throw new TypeError('Failed to fetch');
  };
  chrome.windows.onCreated.fire({});
  await runTimers();
  assert.equal(unhandled.length, 0);
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /Hammerspoon did not answer/);
});

finish();
