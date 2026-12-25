// chrome_extensions/hud/window_names.mjs: that it and
// home/.config/Hammerspoon2/chrome_names_contract.js agree on the paths and fields, and that it
// waits until Hammerspoon has done what was asked. Runs under Node from
// scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import contract from '../../home/.config/Hammerspoon2/chrome_names_contract.js';
import { finish, loadModule, test } from './node_runner.js';

const { ADDRESS } = await loadModule('chrome_extensions/hud', 'hammerspoon.mjs');
const { NAMES_PATH, NAMES_RESULT_PATH, NAMES_VERSION, createWindowNames } = await loadModule(
  'chrome_extensions/hud',
  'window_names.mjs',
);

const PENDING = { ended: false };
const DONE = { ended: true, windows: [{ id: 1, name: 'gsuite' }] };

// Window names over a Hammerspoon that gives a ticket, then each of `results`
// in turn, the last one ever after. `status` is that of every answer.
function setUp(results, { status = 200 } = {}) {
  const sent = [];
  const kept = [];
  const waits = [];
  const names = createWindowNames(
    { setNames: async (map) => kept.push([...map]) },
    {
      fetchFn: async (url, init) => {
        sent.push({ path: url.replace(ADDRESS, ''), body: JSON.parse(init.body) });
        const answer = sent.length === 1 ? { ticket: 'gen-5' } : results[Math.min(sent.length - 2, results.length - 1)];
        return { ok: status === 200, status, json: async () => (status === 200 ? answer : { error: 'too long' }) };
      },
      sleep: async (ms) => waits.push(ms),
    },
  );
  return { names, sent, kept, waits };
}

await test('the address, paths, version and fields are those chrome_names_server.js accepts', async () => {
  assert.equal(ADDRESS, `http://${contract.HOST}:${contract.PORT}`);
  assert.equal(NAMES_PATH, contract.NAMES_PATH);
  assert.equal(NAMES_RESULT_PATH, contract.NAMES_RESULT_PATH);
  assert.equal(NAMES_VERSION, contract.NAMES_VERSION);
  const { names, sent } = setUp([DONE]);
  await names.set(7, 'gsuite');
  assert.deepEqual(Object.keys(sent[0].body).sort(), Object.keys(contract.NAMES_FIELDS).sort());
  assert.deepEqual(Object.keys(sent[1].body).sort(), Object.keys(contract.NAMES_RESULT_FIELDS).sort());
});

await test('names are given, and kept, once what was asked for has ended', async () => {
  const { names, sent, kept } = setUp([PENDING, DONE]);
  assert.deepEqual([...(await names.read())], [[1, 'gsuite']]);
  assert.deepEqual(kept, [[[1, 'gsuite']]]);
  assert.deepEqual(sent, [
    { path: NAMES_PATH, body: { version: NAMES_VERSION } },
    { path: NAMES_RESULT_PATH, body: { version: NAMES_VERSION, ticket: 'gen-5' } },
    { path: NAMES_RESULT_PATH, body: { version: NAMES_VERSION, ticket: 'gen-5' } },
  ]);
});

await test('one that never ends is asked after less and less often, then given up', async () => {
  const read = setUp([PENDING]);
  await assert.rejects(read.names.read(), /Is macOS asking/);
  assert.ok(read.waits.length <= 11, `${read.waits.length} times`);
  assert.deepEqual(read.kept, []);

  // set() polls past Hammerspoon's 8 s CHANGE_TIMEOUT so a hung rename is
  // cancelled server-side before load() rolls back.
  const rename = setUp([PENDING]);
  await assert.rejects(rename.names.set(7, 'gsuite'), /Is macOS asking/);
  const totalWait = rename.waits.reduce((a, b) => a + b, 0);
  assert.ok(totalWait >= 10000, `set waited ${totalWait}ms`);
});

await test('a naming that fails, is refused or reaches no one is an error saying so', async () => {
  await assert.rejects(setUp([{ ended: true, error: 'not authorized' }]).names.set(7, 'x'), /not authorized/);
  await assert.rejects(setUp([], { status: 400 }).names.set(7, 'x'), /refused: too long/);
  const fetchFn = async () => {
    throw new TypeError('Failed to fetch');
  };
  await assert.rejects(createWindowNames({}, { fetchFn }).read(), /Hammerspoon did not answer/);
});

finish();
