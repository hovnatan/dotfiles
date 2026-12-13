// Unit tests for chrome_extensions/new_tabs/action_log.mjs against a fake
// fetch, and that it and home/.hammerspoon/chrome_tabs.lua agree on the
// endpoint and fields. Runs under Node from chrome_new_tabs_extension_test.sh.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { luaConst, luaFieldNames } from './chrome_tabs_contract.mjs';
import { finish, repo, test } from './node_runner.js';

const { ACTION_VERSION, ENDPOINT, logAction } = await import(
  pathToFileURL(path.join(repo, 'chrome_extensions/new_tabs/action_log.mjs')).href
);

await test('posts a message to Hammerspoon, warns when there is none, and throws when it is turned away', async () => {
  const requests = [];
  const warnings = [];
  let answer = async () => ({ ok: true, status: 200 });
  const seams = {
    fetchFn: (url, init) => {
      requests.push({ url, init });
      return answer();
    },
    warn: (msg) => warnings.push(msg),
  };

  await logAction('tab 9 moved', seams);
  assert.equal(requests.length, 1);
  assert.equal(requests[0].url, ENDPOINT);
  assert.equal(requests[0].init.method, 'POST');
  assert.equal(requests[0].init.headers['Content-Type'], 'application/json');
  const body = JSON.parse(requests[0].init.body);
  assert.deepEqual(body, { version: ACTION_VERSION, message: 'tab 9 moved' });
  assert.deepEqual(Object.keys(body).sort(), luaFieldNames('ACTION_FIELDS'));
  assert.deepEqual(warnings, []);

  answer = async () => {
    throw new TypeError('Failed to fetch');
  };
  await logAction('unsent', seams);
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /"unsent" did not reach .*Failed to fetch/);

  answer = async () => ({ ok: false, status: 400 });
  await assert.rejects(logAction('refused', seams), /answered 400 to "refused"/);
  assert.equal(warnings.length, 1);
});

test('the endpoint and version are those chrome_tabs.lua accepts, and the manifest may reach it', () => {
  assert.equal(ENDPOINT, `http://${luaConst('HOST')}:${luaConst('PORT')}${luaConst('ACTION_PATH')}`);
  assert.equal(String(ACTION_VERSION), luaConst('ACTION_VERSION'));
  const manifest = JSON.parse(fs.readFileSync(path.join(repo, 'chrome_extensions/new_tabs/manifest.json'), 'utf8'));
  assert.deepEqual(manifest.host_permissions, [`http://${luaConst('HOST')}/*`]);
});

finish();
