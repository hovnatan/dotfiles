// chrome_extensions/hud/popup.js on a fake page and a fake chrome: which set is
// highlighted as the list is drawn again, and what Enter does. Runs under Node
// from scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import { FakeElement } from './hud_page_doubles.js';
import { finish, loadModule, test } from './node_runner.js';

const { initPopup } = await loadModule('chrome_extensions/hud', 'popup.js');

const NAMES = ['G-Suite', 'Tech', 'Int', 'Harbor', 'Social'];
const WINDOW = 5;
const settle = () => new Promise((resolve) => setImmediate(resolve));

// The popup in window 5, named Tech, drawn once: Hammerspoon has yet to answer.
//   stored    what the session has: { windowNames, setError }
//   failWith  the error the service worker leaves for any request
async function openPopup({ stored = {}, failWith = null } = {}) {
  const ids = Object.fromEntries(
    ['query', 'rows', 'empty', 'save', 'name', 'submit', 'hint', 'error'].map((id) => [id, new FakeElement()]),
  );
  const doc = { getElementById: (id) => ids[id], createElement: () => new FakeElement() };
  const store = { ...stored };
  const sent = [];
  let closed = 0;
  let answer;
  const names = new Promise((resolve) => {
    answer = resolve;
  });
  const sets = NAMES.map((title, i) => ({ id: `set-${i}`, title, children: [{ url: 'https://x/' }] }));
  const bar = { folderType: 'bookmarks-bar', syncing: true, children: [{ title: 'Windows', children: sets }] };
  const chromeApi = {
    storage: {
      session: {
        get: async (defaults) => ({ ...defaults, ...store }),
        set: async (change) => Object.assign(store, change),
        remove: async (key) => {
          delete store[key];
        },
      },
    },
    windows: { getCurrent: async () => ({ id: WINDOW }), getAll: async () => [{ id: WINDOW }, { id: 6 }] },
    bookmarks: { getTree: async () => [{ children: [bar] }] },
    runtime: {
      sendMessage: async (request) => {
        sent.push(request);
        if (failWith) store.setError = failWith;
      },
    },
  };
  const done = initPopup(doc, chromeApi, {
    makeNames: () => ({ read: () => names }),
    close: () => {
      closed += 1;
    },
  });
  await settle();
  return {
    ids,
    sent,
    closed: () => closed,
    // The rows, the one highlighted starred.
    shown: () =>
      ids.rows.children
        .map((row) => row.children[0].textContent + (row.getAttribute('aria-selected') === 'true' ? '*' : ''))
        .join(' '),
    async namesArrive() {
      answer(
        new Map([
          [WINDOW, 'Tech'],
          [6, 'Social'],
        ]),
      );
      await done;
    },
    press: (...keys) => {
      for (const key of keys) ids.query.dispatch('keydown', { key });
    },
    type(text) {
      ids.query.value = text;
      ids.query.dispatch('input');
    },
  };
}

await test('a window whose name is known has its set first from the first draw', async () => {
  const popup = await openPopup({ stored: { windowNames: { [WINDOW]: 'Tech' } } });
  assert.equal(popup.shown(), 'Tech* G-Suite Int Harbor Social');
  await popup.namesArrive();
  assert.equal(popup.shown(), 'Tech* G-Suite Int Harbor Social');
  assert.equal(popup.ids.name.value, 'Tech');
});

await test('a name that arrives late moves the set up, and the highlight with it', async () => {
  const popup = await openPopup();
  assert.equal(popup.shown(), 'G-Suite* Tech Int Harbor Social');
  await popup.namesArrive();
  assert.equal(popup.shown(), 'Tech* G-Suite Int Harbor Social');
});

await test('the highlight stays on the set the user moved to when the list reorders', async () => {
  const byKeys = await openPopup();
  byKeys.press('ArrowDown', 'ArrowDown', 'ArrowDown');
  await byKeys.namesArrive();
  assert.equal(byKeys.shown(), 'Tech G-Suite Int Harbor* Social');

  const byMouse = await openPopup();
  byMouse.ids.rows.children[2].dispatch('mousemove');
  await byMouse.namesArrive();
  assert.equal(byMouse.shown(), 'Tech G-Suite Int* Harbor Social');

  const backToFirst = await openPopup();
  backToFirst.press('ArrowDown', 'ArrowUp');
  await backToFirst.namesArrive();
  assert.equal(backToFirst.shown(), 'Tech G-Suite* Int Harbor Social');
});

await test('typing highlights the first match, and the arrows wrap', async () => {
  const popup = await openPopup();
  await popup.namesArrive();
  popup.press('ArrowDown', 'ArrowDown');
  popup.type('s');
  assert.equal(popup.shown(), 'G-Suite* Social');
  popup.type('');
  popup.press('ArrowUp');
  assert.equal(popup.shown(), 'Tech G-Suite Int Harbor Social*');
  popup.type('none such');
  assert.equal(popup.shown(), '');
  assert.equal(popup.ids.empty.textContent, 'No set of that name');
});

await test('Enter loads the highlighted set here, with Cmd it opens; then the popup closes', async () => {
  const popup = await openPopup({ stored: { windowNames: { [WINDOW]: 'Tech' } } });
  popup.press('Enter');
  await settle();
  popup.ids.query.dispatch('keydown', { key: 'Enter', metaKey: true });
  await settle();
  assert.deepEqual(popup.sent, [
    { type: 'load', setId: 'set-1', windowId: WINDOW },
    { type: 'open', setId: 'set-1', windowId: WINDOW },
  ]);
  assert.equal(popup.closed(), 2);
});

await test('what went wrong shows: left from before, or from a request, which keeps the popup open', async () => {
  const popup = await openPopup({ stored: { setError: 'left over' }, failWith: 'no bookmarks in it' });
  assert.equal(popup.ids.error.textContent, 'left over');
  popup.press('Enter');
  await settle();
  assert.equal(popup.ids.error.textContent, 'no bookmarks in it');
  assert.equal(popup.closed(), 0);
});

finish();
