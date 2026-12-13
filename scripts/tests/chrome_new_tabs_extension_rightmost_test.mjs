// Unit tests for chrome_extensions/new_tabs/rightmost_tabs.mjs against a fake
// chrome.tabs. Runs under Node from chrome_new_tabs_extension_test.sh.
import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { finish, repo, test } from './node_runner.js';

const { createRightmostTabMover, TAB_GROUP_ID_NONE } = await import(
  pathToFileURL(path.join(repo, 'chrome_extensions/new_tabs/rightmost_tabs.mjs')).href
);

// The strip as Chrome 159 keeps it: a tab moved to the end stays in its group
// only when that group is the trailing one, and ungrouping a group's last tab
// leaves it where it is (the mover ungroups no other).
function makeFakeTabsApi(initialTabs, options = {}) {
  let tabs = initialTabs.map((t) => ({ groupId: TAB_GROUP_ID_NONE, pinned: false, ...t }));
  const calls = [];
  const find = (tabId) => {
    const tab = tabs.find((t) => t.id === tabId);
    if (!tab) throw new Error(`No tab with id: ${tabId}.`);
    return tab;
  };
  return {
    calls,
    get tabs() {
      return tabs;
    },
    api: {
      async query({ windowId }) {
        return tabs.filter((t) => t.windowId === windowId).map((t) => ({ ...t }));
      },
      async move(tabId, { index }) {
        calls.push({ op: 'move', tabId, index });
        await options.onMove?.(tabId);
        const tab = find(tabId);
        const rest = tabs.filter((t) => t !== tab);
        const tail = rest.findLast((t) => t.windowId === tab.windowId);
        if (tail.groupId !== tab.groupId) tab.groupId = TAB_GROUP_ID_NONE;
        tabs = [...rest, tab];
        let next = 0;
        for (const t of tabs) {
          if (t.windowId === tab.windowId) {
            t.index = next;
            next += 1;
          }
        }
        return { ...tab };
      },
      async ungroup(tabId) {
        calls.push({ op: 'ungroup', tabId });
        find(tabId).groupId = TAB_GROUP_ID_NONE;
      },
    },
  };
}

// A tab as onCreated gives it: loose unless Chrome made it in a group.
const opened = (tab) => ({ openerTabId: 1, pinned: false, groupId: TAB_GROUP_ID_NONE, ...tab });

await test('moves a tab opened from another to the rightmost edge, and leaves rightmost and pinned ones', async () => {
  const env = makeFakeTabsApi([
    { id: 1, windowId: 10, index: 0, pinned: true },
    { id: 2, windowId: 10, index: 1 },
    { id: 3, windowId: 10, index: 2 },
    { id: 4, windowId: 10, index: 3 },
  ]);
  const actions = [];
  const mover = createRightmostTabMover(env.api, { onAction: (message) => actions.push(message) });

  assert.equal(await mover.handleCreated(opened({ id: 2, windowId: 10, index: 1 })), true);
  assert.deepEqual(
    env.tabs.map((t) => t.id),
    [1, 3, 4, 2],
  );
  assert.deepEqual(env.calls, [{ op: 'move', tabId: 2, index: -1 }]);
  assert.deepEqual(actions, ['tab 2 (window 10, opener 1): moved to the rightmost edge']);

  assert.equal(await mover.handleCreated(opened({ id: 2, windowId: 10, index: 3 })), false);
  assert.equal(await mover.handleCreated(opened({ id: 1, windowId: 10, index: 0, pinned: true })), false);
  assert.equal(env.calls.length, 1);
  assert.equal(actions.length, 1, 'a tab left where it is, in no group, is no action');
});

await test('leaves a tab without an opener, and a new window its first tabs', async () => {
  let clock = 1000;
  const env = makeFakeTabsApi([
    { id: 1, windowId: 10, index: 0, groupId: 50 },
    { id: 2, windowId: 10, index: 1, groupId: 50 },
    { id: 3, windowId: 10, index: 2 },
    { id: 21, windowId: 20, index: 0, groupId: 60 },
    { id: 22, windowId: 20, index: 1, groupId: 60 },
    { id: 23, windowId: 20, index: 2 },
  ]);
  const mover = createRightmostTabMover(env.api, { now: () => clock });

  // A reopened tab, or "New tab in group": back in its group with no opener.
  assert.equal(await mover.handleCreated({ id: 2, windowId: 10, index: 1, groupId: 50 }), false);

  // A restored window's tabs can have openers.
  mover.handleWindowCreated({ id: 20 });
  clock = 1010;
  assert.equal(await mover.handleCreated(opened({ id: 22, windowId: 20, index: 1, openerTabId: 21 })), false);
  // Another window is not held back by it.
  assert.equal(await mover.handleCreated(opened({ id: 1, windowId: 10, index: 0, groupId: 50, openerTabId: 2 })), true);
  assert.deepEqual(env.calls, [{ op: 'move', tabId: 1, index: -1 }]);

  // Once the window has settled, a link opened in it moves.
  clock = 3500;
  assert.equal(
    await mover.handleCreated(opened({ id: 21, windowId: 20, index: 0, groupId: 60, openerTabId: 22 })),
    true,
  );
  assert.deepEqual(
    env.tabs.filter((t) => t.windowId === 20).map((t) => [t.id, t.groupId]),
    [
      [22, 60],
      [23, TAB_GROUP_ID_NONE],
      [21, TAB_GROUP_ID_NONE],
    ],
  );
});

await test('takes a tab opened in a tab group out of it, wherever the group sits', async () => {
  // Loose tabs to the right: the move to the end takes it out of the group.
  const withLoose = makeFakeTabsApi([
    { id: 1, windowId: 10, index: 0, groupId: 50 },
    { id: 9, windowId: 10, index: 1, groupId: 50 },
    { id: 2, windowId: 10, index: 2, groupId: 50 },
    { id: 3, windowId: 10, index: 3 },
  ]);
  const actions = [];
  const onAction = (message) => actions.push(message);
  assert.equal(
    await createRightmostTabMover(withLoose.api, { onAction }).handleCreated(
      opened({ id: 9, windowId: 10, index: 1, groupId: 50 }),
    ),
    true,
  );
  assert.deepEqual(actions, ['tab 9 (window 10, opener 1): moved to the rightmost edge, taken out of group 50']);
  assert.deepEqual(
    withLoose.tabs.map((t) => [t.id, t.groupId]),
    [
      [1, 50],
      [2, 50],
      [3, TAB_GROUP_ID_NONE],
      [9, TAB_GROUP_ID_NONE],
    ],
  );
  assert.deepEqual(withLoose.calls, [{ op: 'move', tabId: 9, index: -1 }]);

  // In the trailing group: moved to its end it is still a member, so it is ungrouped there.
  const trailing = makeFakeTabsApi([
    { id: 1, windowId: 10, index: 0, groupId: 50 },
    { id: 9, windowId: 10, index: 1, groupId: 50 },
    { id: 2, windowId: 10, index: 2, groupId: 50 },
  ]);
  assert.equal(
    await createRightmostTabMover(trailing.api).handleCreated(opened({ id: 9, windowId: 10, index: 1, groupId: 50 })),
    true,
  );
  assert.deepEqual(
    trailing.tabs.map((t) => [t.id, t.groupId]),
    [
      [1, 50],
      [2, 50],
      [9, TAB_GROUP_ID_NONE],
    ],
  );
  assert.deepEqual(trailing.calls, [
    { op: 'move', tabId: 9, index: -1 },
    { op: 'ungroup', tabId: 9 },
  ]);

  // Already the last tab of the trailing group: ungrouped without a move.
  const last = makeFakeTabsApi([
    { id: 1, windowId: 10, index: 0, groupId: 50 },
    { id: 9, windowId: 10, index: 1, groupId: 50 },
  ]);
  assert.equal(
    await createRightmostTabMover(last.api, { onAction }).handleCreated(
      opened({ id: 9, windowId: 10, index: 1, groupId: 50 }),
    ),
    true,
  );
  assert.deepEqual(last.calls, [{ op: 'ungroup', tabId: 9 }]);
  assert.equal(actions.at(-1), 'tab 9 (window 10, opener 1): already at the rightmost edge, taken out of group 50');
});

await test('leaves a tab Chrome grouped after creating it: a saved group opened from the bookmarks bar', async () => {
  // As Chrome 160 opens one: each tab is created loose with the tab in front
  // as its opener, and is in the new group before the mover looks.
  for (const frontGroup of [TAB_GROUP_ID_NONE, 50]) {
    const env = makeFakeTabsApi([
      { id: 1, windowId: 10, index: 0, groupId: frontGroup },
      { id: 5, windowId: 10, index: 1, groupId: 70 },
      { id: 6, windowId: 10, index: 2, groupId: 70 },
      { id: 2, windowId: 10, index: 3 },
    ]);
    const actions = [];
    const mover = createRightmostTabMover(env.api, { onAction: (message) => actions.push(message) });
    assert.equal(await mover.handleCreated(opened({ id: 5, windowId: 10, index: 1 })), false);
    assert.equal(await mover.handleCreated(opened({ id: 6, windowId: 10, index: 2 })), false);
    assert.deepEqual(env.calls, []);
    assert.deepEqual(actions, [
      'tab 5 (window 10, opener 1): left alone, its group went from -1 to 70',
      'tab 6 (window 10, opener 1): left alone, its group went from -1 to 70',
    ]);
  }

  // A tab made in a group and dragged out of it before the mover looks.
  const dragged = makeFakeTabsApi([
    { id: 1, windowId: 10, index: 0, groupId: 50 },
    { id: 9, windowId: 10, index: 1 },
    { id: 2, windowId: 10, index: 2 },
  ]);
  assert.equal(
    await createRightmostTabMover(dragged.api).handleCreated(opened({ id: 9, windowId: 10, index: 1, groupId: 50 })),
    false,
  );
  assert.deepEqual(dragged.calls, []);
});

await test('retries a drag lock, ignores closed tabs, keeps rapid opens in order, and reports other errors', async () => {
  let lockFailures = 2;
  const sleeps = [];
  const errors = [];
  const env = makeFakeTabsApi(
    [
      { id: 1, windowId: 10, index: 0 },
      { id: 10, windowId: 10, index: 1 },
      { id: 11, windowId: 10, index: 2 },
      { id: 2, windowId: 10, index: 3 },
    ],
    {
      onMove: async (tabId) => {
        if (tabId === 10 && lockFailures > 0) {
          lockFailures -= 1;
          throw new Error('Tabs cannot be edited right now (user may be dragging a tab).');
        }
      },
    },
  );
  const mover = createRightmostTabMover(env.api, {
    sleep: async (ms) => {
      sleeps.push(ms);
    },
    onError: (err) => errors.push(err),
  });

  const [first, second] = await Promise.all([
    mover.handleCreated(opened({ id: 10, windowId: 10, index: 1 })),
    mover.handleCreated(opened({ id: 11, windowId: 10, index: 2 })),
  ]);
  assert.equal(first, true);
  assert.equal(second, true);
  assert.deepEqual(sleeps, [50, 150]);
  assert.deepEqual(
    env.tabs.map((t) => t.id),
    [1, 2, 10, 11],
  );

  assert.equal(await mover.handleCreated(opened({ id: 999, windowId: 10, index: 0 })), false);
  assert.equal(errors.length, 0);

  // An unexpected error is reported and does not stall the moves behind it.
  const failingEnv = makeFakeTabsApi(
    [
      { id: 1, windowId: 20, index: 0 },
      { id: 2, windowId: 20, index: 1 },
      { id: 3, windowId: 20, index: 2 },
    ],
    {
      onMove: async (tabId) => {
        if (tabId === 1) throw new Error('unexpected permission failure');
      },
    },
  );
  const failed = [];
  const failingMover = createRightmostTabMover(failingEnv.api, {
    onError: (err) => errors.push(err),
    onAction: (message) => failed.push(message),
  });
  assert.equal(await failingMover.handleCreated(opened({ id: 1, windowId: 20, index: 0 })), false);
  assert.equal(errors.length, 1);
  assert.deepEqual(failed, ['tab 1 (window 20, opener 1): move failed: Error: unexpected permission failure']);
  assert.equal(await failingMover.handleCreated(opened({ id: 2, windowId: 20, index: 1 })), true);
  assert.deepEqual(
    failingEnv.tabs.map((t) => t.id),
    [1, 3, 2],
  );
});

finish();
