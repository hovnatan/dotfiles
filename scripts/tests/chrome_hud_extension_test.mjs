// Unit tests for chrome_hud_extension/snapshot.mjs, and that it and
// home/.hammerspoon/chrome_tabs.lua agree on the snapshot's endpoint and fields.
// Runs under Node from scripts/tests/hud_test.sh.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const repo = process.argv[2];
const logPath = process.argv[3];
assert(repo, 'pass the repo path');
assert(logPath, 'pass the event log path');

const { ENDPOINT, SNAPSHOT_VERSION, buildSnapshot } = await import(
  pathToFileURL(path.join(repo, 'chrome_hud_extension/snapshot.mjs')).href
);
// chrome.tabGroups.TAB_GROUP_ID_NONE
const TAB_GROUP_ID_NONE = -1;

let scenario = 'setup';
function note(msg) {
  const line = `${new Date().toISOString().replace(/\.\d{3}Z$/, 'Z')} [${scenario}] ${msg}\n`;
  fs.appendFileSync(logPath, line);
  process.stdout.write(line);
}

let failures = 0;
function test(name, fn) {
  scenario = name;
  try {
    fn();
    note('PASS');
  } catch (err) {
    failures += 1;
    note(`FAIL: ${err.stack || err}`);
  }
}

test('picks the first named tab group in tab-strip order regardless of which tab is active', () => {
  const groups = [
    { id: 10, title: 'gsuite', collapsed: false },
    { id: 20, title: 'docs', collapsed: false },
  ];
  const windows = [
    {
      id: 1,
      type: 'normal',
      incognito: false,
      state: 'normal',
      focused: true,
      // Deliberately out of index order to verify sorting by tab.index.
      tabs: [
        { index: 3, active: true, title: 'Standup Notes', groupId: 20, audible: false },
        { index: 0, active: false, title: 'Pinned Mail', groupId: TAB_GROUP_ID_NONE, pinned: true },
        { index: 2, active: false, title: 'Loose Tab', groupId: TAB_GROUP_ID_NONE },
        { index: 1, active: false, title: 'Calendar', groupId: 10 },
      ],
    },
    {
      id: 2,
      type: 'normal',
      incognito: false,
      state: 'minimized',
      focused: false,
      tabs: [
        { index: 0, active: false, title: 'Inbox', groupId: 10 },
        { index: 1, active: true, title: 'New Tab', groupId: TAB_GROUP_ID_NONE },
      ],
    },
  ];

  const snap = buildSnapshot('prof-1', windows, groups, 1700000000000);
  assert.equal(snap.version, SNAPSHOT_VERSION);
  assert.equal(snap.profileKey, 'prof-1');
  assert.equal(snap.sentAt, 1700000000000);
  assert.equal(snap.windows.length, 2);

  assert.deepEqual(snap.windows[0], {
    id: 1,
    incognito: false,
    minimized: false,
    fullscreen: false,
    focused: true,
    activeTabTitle: 'Standup Notes',
    activeTabAudible: false,
    activeTabGroup: 'docs',
    firstGroup: 'gsuite',
  });

  assert.deepEqual(snap.windows[1], {
    id: 2,
    incognito: false,
    minimized: true,
    fullscreen: false,
    focused: false,
    activeTabTitle: 'New Tab',
    activeTabAudible: false,
    firstGroup: 'gsuite',
  });
  assert.equal('activeTabGroup' in snap.windows[1], false);
});

test('skips unnamed or whitespace-only tab groups and handles collapsed groups', () => {
  const groups = [
    { id: 1, title: '', collapsed: false },
    { id: 2, title: '   ', collapsed: false },
    { id: 3, title: '  ops  ', collapsed: true },
  ];
  const windows = [
    {
      id: 10,
      type: 'normal',
      incognito: false,
      state: 'fullscreen',
      focused: false,
      tabs: [
        { index: 0, active: true, title: 'Blank Group Tab', groupId: 1, audible: true },
        { index: 1, active: false, title: 'Spaces Group Tab', groupId: 2 },
        { index: 2, active: false, title: 'Grafana', groupId: 3 },
      ],
    },
    {
      id: 11,
      type: 'normal',
      incognito: true,
      state: 'normal',
      focused: false,
      tabs: [{ index: 0, active: true, title: 'Only Unnamed', groupId: 1 }],
    },
  ];

  const snap = buildSnapshot('prof-2', windows, groups, 1700000000100);
  assert.deepEqual(snap.windows[0], {
    id: 10,
    incognito: false,
    minimized: false,
    fullscreen: true,
    focused: false,
    activeTabTitle: 'Blank Group Tab',
    activeTabAudible: true,
    firstGroup: 'ops',
  });
  assert.equal('activeTabGroup' in snap.windows[0], false);

  assert.deepEqual(snap.windows[1], {
    id: 11,
    incognito: true,
    minimized: false,
    fullscreen: false,
    focused: false,
    activeTabTitle: 'Only Unnamed',
    activeTabAudible: false,
  });
  assert.equal('firstGroup' in snap.windows[1], false);
});

test('filters out non-normal windows such as popups and devtools', () => {
  const groups = [{ id: 1, title: 'dev' }];
  const windows = [
    { id: 1, type: 'popup', state: 'normal', tabs: [{ index: 0, active: true, title: 'Auth', groupId: -1 }] },
    { id: 2, type: 'devtools', state: 'normal', tabs: [{ index: 0, active: true, title: 'DevTools', groupId: -1 }] },
    { id: 3, type: 'app', state: 'normal', tabs: [{ index: 0, active: true, title: 'PWA', groupId: -1 }] },
    { id: 4, type: 'normal', state: 'normal', tabs: [{ index: 0, active: true, title: 'PR #1', groupId: 1 }] },
  ];

  const snap = buildSnapshot('prof-3', windows, groups, 1700000000200);
  assert.equal(snap.windows.length, 1);
  assert.equal(snap.windows[0].id, 4);
  assert.equal(snap.windows[0].firstGroup, 'dev');
});

test('the endpoint, version and window fields are those chrome_tabs.lua accepts', () => {
  const lua = fs.readFileSync(path.join(repo, 'home/.hammerspoon/chrome_tabs.lua'), 'utf8');
  const luaConst = (name) => {
    const found = lua.match(new RegExp(`^local ${name} = "?([^"\\n]+)"?$`, 'm'));
    assert(found, `chrome_tabs.lua has no "local ${name} = ..." line`);
    return found[1];
  };
  assert.equal(ENDPOINT, `http://${luaConst('HOST')}:${luaConst('PORT')}${luaConst('PATH')}`);
  assert.equal(String(SNAPSHOT_VERSION), luaConst('SNAPSHOT_VERSION'));

  const table = lua.match(/^local WINDOW_FIELDS = \{\n([^}]*)\}$/m);
  assert(table, 'chrome_tabs.lua has no WINDOW_FIELDS table');
  const luaFields = [...table[1].matchAll(/^\s*(\w+) = /gm)].map((found) => found[1]);
  const groups = [{ id: 1, title: 'ops' }];
  const windows = [{ id: 1, tabs: [{ index: 0, active: true, title: 'Grafana', groupId: 1 }] }];
  const sent = Object.keys(buildSnapshot('prof-4', windows, groups).windows[0]);
  assert.deepEqual(sent.sort(), luaFields.sort());
});

scenario = 'summary';
if (failures > 0) {
  note(`FAILED: ${failures} scenario(s)`);
  process.exit(1);
}
note('ALL PASSED');
