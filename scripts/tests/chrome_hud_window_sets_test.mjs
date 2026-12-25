// chrome_extensions/hud/window_sets.mjs over a fake chrome with bookmarks and
// windows, and popup_rows.mjs, what the popup lists. Runs under Node from
// scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import { finish, loadModule, test } from './node_runner.js';

const { createWindowSets } = await loadModule('chrome_extensions/hud', 'window_sets.mjs');
const { saveAction, setRows } = await loadModule('chrome_extensions/hud', 'popup_rows.mjs');

let nextId;
const page = (url) => ({ id: String(nextId++), title: `Title of ${url}`, url });
const folder = (title, ...children) => ({ id: String(nextId++), title, children });

// `bars`: what is on each bookmarks bar, the last of which syncs. `open`: the
// profile's windows, { id, name, urls }.
function setUp({ bars = () => [[]], open = [], nameWindow = async () => {} } = {}) {
  nextId = 1;
  const tree = folder('');
  bars().forEach((children, i, all) => {
    const bar = folder(`Bar ${i}`, ...children);
    tree.children.push({ ...bar, folderType: 'bookmarks-bar', syncing: i === all.length - 1 });
  });
  const find = (id, node = tree) =>
    node.id === id ? node : (node.children ?? []).map((child) => find(id, child)).find(Boolean);
  for (const win of open) {
    win.tabs = win.tabs ?? (win.urls ?? []).map(page);
  }
  const tabsOf = (windowId) => open.find((win) => win.id === windowId).tabs;
  const calls = [];
  const names = new Map(open.filter((win) => win.name).map((win) => [win.id, win.name]));
  // Another profile's window, of a name in use here too.
  names.set(900, 'gsuite');
  const chromeApi = {
    bookmarks: {
      getTree: async () => structuredClone([tree]),
      getSubTree: async (id) => structuredClone([find(id)]),
      create: async ({ parentId, title, url }) => {
        const node = url ? { ...page(url), title } : folder(title);
        find(parentId).children.push(node);
        return structuredClone({ ...node, children: undefined });
      },
      remove: async (id) => {
        const parent = (function up(node) {
          return node.children?.some((child) => child.id === id) ? node : (node.children ?? []).map(up).find(Boolean);
        })(tree);
        parent.children = parent.children.filter((child) => child.id !== id);
      },
    },
    tabs: {
      query: async ({ windowId }) => tabsOf(windowId).map((tab) => ({ ...tab })),
      create: async ({ windowId, url, active }) => {
        if (url === 'bad:') {
          throw new Error('Invalid url');
        }
        const tab = { ...page(url), active };
        tabsOf(windowId).push(tab);
        return { ...tab };
      },
      remove: async (ids) => {
        const list = Array.isArray(ids) ? ids : [ids];
        // Chrome's tabs.remove schema requires minItems: 1 for array arguments.
        assert.ok(list.length > 0, 'tabs.remove requires at least one tab id');
        for (const id of list) {
          const owner = open.find((win) => win.tabs.some((tab) => tab.id === id));
          if (!owner) {
            throw new Error(`No tab with id: ${id}.`);
          }
          owner.tabs.splice(
            owner.tabs.findIndex((tab) => tab.id === id),
            1,
          );
        }
      },
    },
    windows: {
      getAll: async () => open.map(({ id }) => ({ id })),
      update: async (id, change) => calls.push(['update', id, change]),
      create: async (what) => {
        calls.push(['create', what]);
        return { id: 77 };
      },
    },
  };
  const sets = createWindowSets(chromeApi, {
    read: async () => names,
    set: async (id, name) => {
      await nameWindow({ id, name, tabsOf });
      calls.push(['name', id, name]);
    },
  });
  const show = (node) => node.url ?? { [node.title]: node.children.map(show) };
  const idOf = async (name) => (await sets.list()).find((set) => set.name === name).id;
  const shown = (windowId) => tabsOf(windowId).map((tab) => tab.url + (tab.active ? ' in front' : ''));
  return { sets, calls, idOf, shown, bar: (i = 0) => tree.children[i].children.map(show) };
}

const GSUITE = () => [
  [page('https://loose/'), folder('Windows', folder('gsuite', page('https://a/'), page('https://b/')))],
];

await test('loading a set puts its pages in place of the tabs and names the window', async () => {
  const open = [
    { id: 1, name: 'other', urls: ['https://x/', 'https://y/'] },
    { id: 2, name: 'gsuite', urls: ['https://z/'] },
  ];
  const { sets, calls, idOf, shown } = setUp({ bars: GSUITE, open });
  await sets.load(await idOf('gsuite'), 1);
  assert.deepEqual(shown(1), ['https://a/ in front', 'https://b/']);
  assert.deepEqual(shown(2), ['https://z/'], 'another window of the name is left alone');
  assert.deepEqual(calls, [['name', 1, 'gsuite']]);
});

await test('a set that cannot be loaded leaves the window its tabs', async () => {
  const open = () => [{ id: 1, urls: ['https://x/', 'https://y/'] }];
  const nameWindow = async () => {
    throw new Error('Hammerspoon did not answer');
  };
  let world = setUp({ bars: GSUITE, open: open(), nameWindow });
  await assert.rejects(world.sets.load(await world.idOf('gsuite'), 1), /did not answer/);
  assert.deepEqual(world.shown(1), ['https://x/', 'https://y/']);

  // Failing on the first bookmark must not call tabs.remove([]) or mask the error.
  const firstBad = () => [[folder('Windows', folder('api', page('bad:'), page('https://a/')))]];
  world = setUp({ bars: firstBad, open: open() });
  await assert.rejects(world.sets.load(await world.idOf('api'), 1), /Invalid url/);
  assert.deepEqual(world.shown(1), ['https://x/', 'https://y/']);
  assert.deepEqual(world.calls, []);

  // Failing on a later bookmark rolls back the earlier added tab.
  const secondBad = () => [[folder('Windows', folder('api', page('https://a/'), page('bad:')))]];
  world = setUp({ bars: secondBad, open: open() });
  await assert.rejects(world.sets.load(await world.idOf('api'), 1), /Invalid url/);
  assert.deepEqual(world.shown(1), ['https://x/', 'https://y/']);
  assert.deepEqual(world.calls, []);

  // If one added tab closed before rollback, the rest still roll back and the original error propagates.
  const closeFirstAddedAndFail = async ({ tabsOf }) => {
    const winTabs = tabsOf(1);
    winTabs.splice(2, 1);
    throw new Error('Hammerspoon did not answer');
  };
  world = setUp({ bars: GSUITE, open: open(), nameWindow: closeFirstAddedAndFail });
  await assert.rejects(world.sets.load(await world.idOf('gsuite'), 1), /did not answer/);
  assert.deepEqual(world.shown(1), ['https://x/', 'https://y/']);
});

await test('opening a set opens its pages in a new window and names it', async () => {
  const { sets, calls, idOf } = setUp({ bars: GSUITE, open: [{ id: 1, name: 'other' }] });
  await sets.open(await idOf('gsuite'));
  assert.deepEqual(calls, [
    ['create', { url: ['https://a/', 'https://b/'], focused: true }],
    ['name', 77, 'gsuite'],
  ]);
});

await test('opening a set whose window is open brings that forward', async () => {
  const { sets, calls, idOf } = setUp({ bars: GSUITE, open: [{ id: 1 }, { id: 2, name: 'gsuite' }] });
  await sets.open(await idOf('gsuite'));
  assert.deepEqual(calls, [['update', 2, { focused: true }]]);
});

await test('a window is saved in tab order without its blank or URL-less tabs, and named', async () => {
  const open = [
    {
      id: 1,
      tabs: [page('https://x/'), page('chrome://newtab/'), { id: '90', title: 'Uncommitted' }, page('https://y/')],
    },
  ];
  const { sets, calls, bar } = setUp({ open });
  await sets.save(1, ' api ');
  assert.deepEqual(bar(), [{ Windows: [{ api: ['https://x/', 'https://y/'] }] }]);
  assert.deepEqual(calls, [['name', 1, 'api']]);
});

await test('saving over a set replaces its pages and leaves the rest alone', async () => {
  const { sets, bar } = setUp({ bars: GSUITE, open: [{ id: 1, urls: ['https://b/', 'https://c/'] }] });
  await sets.save(1, 'gsuite');
  assert.deepEqual(bar(), ['https://loose/', { Windows: [{ gsuite: ['https://b/', 'https://c/'] }] }]);
});

await test('saving when naming fails leaves existing bookmarks untouched', async () => {
  const nameWindow = async () => {
    throw new Error('Hammerspoon did not answer');
  };
  const world = setUp({ bars: GSUITE, open: [{ id: 1, urls: ['https://z/'] }], nameWindow });
  const before = world.bar();
  await assert.rejects(world.sets.save(1, 'gsuite'), /did not answer/);
  assert.deepEqual(world.bar(), before);
});

await test('a new Windows folder goes on the bar that syncs; one on either is used', async () => {
  const open = [{ id: 1, urls: ['https://x/'] }];
  let world = setUp({ bars: () => [[], []], open });
  await world.sets.save(1, 'api');
  assert.deepEqual([world.bar(0), world.bar(1)], [[], [{ Windows: [{ api: ['https://x/'] }] }]]);
  world = setUp({ bars: () => [[folder('Windows')], []], open });
  await world.sets.save(1, 'api');
  assert.deepEqual([world.bar(0), world.bar(1)], [[{ Windows: [{ api: ['https://x/'] }] }], []]);
});

await test('what is not clear is an error that changes nothing', async () => {
  const open = [
    { id: 1, urls: ['https://x/'] },
    { id: 2, urls: ['chrome://newtab/'] },
  ];
  const refuses = async (bars, act, why) => {
    const world = setUp({ bars, open });
    const before = world.bar();
    await assert.rejects(act(world), why);
    assert.deepEqual(world.bar(), before);
    assert.deepEqual(world.calls, []);
  };
  const saveAs =
    (name, windowId = 1) =>
    (world) =>
      world.sets.save(windowId, name);
  const openSet = (name) => async (world) => world.sets.open(await world.idOf(name));
  const within =
    (...children) =>
    () => [[folder('Windows', ...children.map((make) => make()))]];
  const nested = () => folder('api', page('https://a/'), folder('old'));

  await refuses(GSUITE, saveAs('  '), /needs a name/);
  await refuses(GSUITE, saveAs('gsuite', 2), /no pages to save/);
  await refuses(within(nested), saveAs('api'), /has a folder in it, "old"/);
  await refuses(within(nested), openSet('api'), /has a folder in it, "old"/);
  await refuses(
    within(() => folder('api')),
    openSet('api'),
    /no bookmarks in it/,
  );
  await refuses(
    within(
      () => folder('api'),
      () => folder('api'),
    ),
    saveAs('api'),
    /2 folders named "api"/,
  );
  await refuses(() => [[folder('Windows'), folder('Windows')]], saveAs('api'), /2 folders named "Windows"/);
});

const SETS = [
  { id: '1', name: 'api-docs', count: 1 },
  { id: '2', name: 'api', count: 4 },
  { id: '3', name: 'gsuite', count: 2 },
];

await test('the popup lists the sets that match, one of that very name first, then this window', () => {
  const texts = (given) =>
    setRows({ sets: SETS, ownName: null, openNames: null, query: '', ...given }).map(
      (row) => `${row.text} | ${row.detail}`,
    );
  assert.deepEqual(texts({}), ['api-docs | 1 tab', 'api | 4 tabs', 'gsuite | 2 tabs']);
  assert.deepEqual(texts({ query: 'API ', openNames: new Set(['api']) }), ['api | open', 'api-docs | 1 tab']);
  assert.deepEqual(texts({ ownName: 'gsuite' }), ['gsuite | 2 tabs', 'api-docs | 1 tab', 'api | 4 tabs']);
  assert.deepEqual(texts({ ownName: 'api-docs', query: 'api' }), ['api | 4 tabs', 'api-docs | 1 tab']);
  assert.deepEqual(texts({ ownName: 'unsaved' }), texts({}));
  assert.deepEqual(texts({ query: 'new' }), []);
});

await test('the popup says when saving would replace a set', () => {
  assert.deepEqual(saveAction({ sets: SETS, name: ' gsuite ' }), {
    label: 'Update',
    hint: 'Replaces the 2 tabs saved in it',
  });
  assert.deepEqual(saveAction({ sets: SETS, name: 'gsu' }), { label: 'Save', hint: '' });
});

finish();
