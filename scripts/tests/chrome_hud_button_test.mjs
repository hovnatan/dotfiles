// chrome_extensions/hud/button.mjs, told of changes through session.mjs's
// onChange: what each tab's toolbar button shows, and that no tab is painted
// for nothing. Runs under Node from scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import { finish, loadModule, test } from './node_runner.js';

const { createButton } = await loadModule('chrome_extensions/hud', 'button.mjs');
const { createSession } = await loadModule('chrome_extensions/hud', 'session.mjs');

function setUp() {
  const open = [
    { id: 1, windowId: 10 },
    { id: 2, windowId: 10 },
    { id: 3, windowId: 20 },
  ];
  const shown = {};
  const world = { painted: [], color: null };
  const set =
    (field) =>
    async ({ tabId, ...value }) => {
      if (tabId === 99) {
        throw new Error('No tab with id: 99.');
      }
      world.painted.push(tabId);
      shown[tabId] = { ...shown[tabId], [field]: Object.values(value)[0] };
    };
  const kept = {};
  const listeners = [];
  // As chrome.storage: a value set to what it was is no change.
  const change = async (key, newValue) => {
    const oldValue = kept[key];
    if (JSON.stringify(oldValue) === JSON.stringify(newValue)) {
      return;
    }
    kept[key] = newValue;
    for (const listener of listeners) {
      await listener({ [key]: { oldValue, newValue } });
    }
  };
  const session = createSession({
    get: async (defaults) => ({ ...defaults, ...JSON.parse(JSON.stringify(kept)) }),
    set: async (values) => {
      for (const [key, value] of Object.entries(values)) await change(key, value);
    },
    remove: (key) => change(key, undefined),
    onChanged: {
      addListener: (fn) => listeners.push(fn),
    },
  });
  const button = createButton(
    {
      action: {
        setBadgeText: set('badge'),
        setTitle: set('title'),
        setBadgeBackgroundColor: async ({ color }) => {
          world.color = color;
        },
      },
      tabs: { query: async () => open },
    },
    session,
  );
  session.onChange(button.update);
  // The tabs painted since last asked.
  const painted = () => [...new Set(world.painted.splice(0))].sort();
  const texts = () => [1, 2, 3].map((id) => (shown[id] ? `${shown[id].badge}|${shown[id].title}` : '-'));
  return { button, session, texts, painted, world };
}

await test("a window's tabs show its name, cut to four letters in the badge, and only they are painted", async () => {
  const { session, texts, painted } = setUp();
  await session.setNames(new Map([[10, 'gsuite']]));
  assert.deepEqual(texts(), ['gsui|gsuite', 'gsui|gsuite', '-']);
  assert.deepEqual(painted(), [1, 2]);
  await session.setNames(new Map([[10, 'gsuite']]));
  assert.deepEqual(painted(), [], 'nothing changed');
  await session.setNames(new Map([[20, 'é👍🏽x']]));
  assert.deepEqual(texts().slice(0, 2), ['|Window sets', '|Window sets'], 'a name taken away goes');
});

await test('a new or loading tab is painted where there is something to show; a moved one always', async () => {
  const { button, session, texts, painted } = setUp();
  await session.setNames(new Map([[10, 'gsuite']]));
  painted();
  await button.paintNewTab({ id: 3, windowId: 20 });
  assert.deepEqual(painted(), []);
  await button.paintNewTab({ id: 3, windowId: 10 });
  assert.equal(texts()[2], 'gsui|gsuite');
  await button.paintTab({ id: 3, windowId: 20 });
  assert.equal(texts()[2], '|Window sets');
  await button.paintTab({ id: 99, windowId: 10 });
});

await test('an error shows on every tab, in its color, until it is read, once', async () => {
  const { button, session, texts, world } = setUp();
  await button.paintColor();
  const usual = world.color;
  await session.setNames(new Map([[10, 'gsuite']]));
  await session.keepError('no Hammerspoon');
  assert.deepEqual(texts(), ['!|gsuite', '!|gsuite', '!|Window sets']);
  assert.notEqual(world.color, usual);
  assert.equal(await session.takeError(), 'no Hammerspoon');
  assert.deepEqual(texts(), ['gsui|gsuite', 'gsui|gsuite', '|Window sets']);
  assert.equal(world.color, usual);
  assert.equal(await session.takeError(), null);
});

finish();
