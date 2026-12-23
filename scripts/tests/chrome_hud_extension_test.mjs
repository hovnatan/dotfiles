// Unit tests for chrome_extensions/hud/snapshot.mjs, and that it and
// home/.hammerspoon/chrome_tabs.lua agree on the snapshot's endpoint and fields.
// Runs under Node from scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import { luaConst, luaFieldNames } from './chrome_tabs_contract.mjs';
import { finish, loadModule, test } from './node_runner.js';

const { ADDRESS } = await loadModule('chrome_extensions/hud', 'hammerspoon.mjs');
const { SNAPSHOT_PATH, SNAPSHOT_VERSION, buildSnapshot } = await loadModule('chrome_extensions/hud', 'snapshot.mjs');

test('reports each window by its tab in front, and sound in any tab', () => {
  const windows = [
    {
      id: 1,
      type: 'normal',
      incognito: false,
      state: 'normal',
      focused: true,
      tabs: [
        { active: false, title: 'Calendar', audible: false },
        { active: true, title: 'Standup Notes', audible: false },
      ],
    },
    {
      id: 2,
      type: 'normal',
      incognito: true,
      state: 'minimized',
      focused: false,
      tabs: [
        { active: false, title: 'Radio', audible: true },
        { active: true, title: 'New Tab' },
      ],
    },
    { id: 3, type: 'normal', state: 'fullscreen', tabs: [{ active: true, title: 'Meet', audible: true }] },
  ];

  assert.deepEqual(buildSnapshot('prof-1', windows, 1700000000000), {
    version: SNAPSHOT_VERSION,
    profileKey: 'prof-1',
    sentAt: 1700000000000,
    windows: [
      {
        id: 1,
        incognito: false,
        minimized: false,
        fullscreen: false,
        focused: true,
        activeTabTitle: 'Standup Notes',
        activeTabAudible: false,
        anyTabAudible: false,
      },
      {
        id: 2,
        incognito: true,
        minimized: true,
        fullscreen: false,
        focused: false,
        activeTabTitle: 'New Tab',
        activeTabAudible: false,
        anyTabAudible: true,
      },
      {
        id: 3,
        incognito: false,
        minimized: false,
        fullscreen: true,
        focused: false,
        activeTabTitle: 'Meet',
        activeTabAudible: true,
        anyTabAudible: true,
      },
    ],
  });
});

test('the address, version and window fields are those chrome_tabs.lua accepts', () => {
  assert.equal(ADDRESS, `http://${luaConst('HOST')}:${luaConst('PORT')}`);
  assert.equal(SNAPSHOT_PATH, luaConst('SNAPSHOT_PATH'));
  assert.equal(String(SNAPSHOT_VERSION), luaConst('SNAPSHOT_VERSION'));

  const windows = [{ id: 1, tabs: [{ active: true, title: 'Grafana' }] }];
  const sent = Object.keys(buildSnapshot('prof-4', windows).windows[0]);
  assert.deepEqual(sent.sort(), luaFieldNames('WINDOW_FIELDS'));
});

finish();
