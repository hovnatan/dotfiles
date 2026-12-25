// Hammerspoon 2's hud_rows.js and what it reads titles with (chrome_titles.js, ghostty.js),
// rex_sessions.js, and hud_icons.js.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { running, settled, world } = d;

const GHOSTTY = d.app('com.mitchellh.ghostty', 'Ghostty');
const REX = d.app('com.superlogical.rex', 'Rex');
const VIEWER = d.app('com.hovnatan.zathura.viewer', 'Zathura');
const LOCAL_STATE = `${d.HOME}/Library/Application Support/Google/Chrome/Local State`;
const PROFILES = {
  Default: { name: 'work.example', profile_color_seed: 0xff0b57d0 | 0 },
  'Profile 1': { name: 'Person', profile_color_seed: 0xffffee00 | 0 },
  'Profile 2': { name: 'Plain' },
};
const NO_SESSIONS = { machines: () => [] };

const list = (...wins) =>
  wins.map(([app, title, isMinimized = false], i) => ({
    id: i + 1,
    title,
    appName: app.name,
    appBundleId: app.bundleID,
    isMinimized,
  }));

const loadRows = () =>
  ui.load('hud_rows.js', {
    files: { [LOCAL_STATE]: JSON.stringify({ profile: { info_cache: PROFILES } }) },
    stubs: {
      'local_config.js': {
        machine_colors: { vm: '#0b57d0' },
        work_chrome_profile: 'Default',
        default_chrome_profile: 'Profile 1',
      },
    },
  });
const rowsOf = (wins, sessions = NO_SESSIONS) => [
  ...loadRows()
    .build(list(...wins), 'dark', sessions)
    .values(),
];

async function main() {
  await test('Chrome: the tab, and its profile as an Emblem on the color Chrome gives it', () => {
    const [work, own, plain, guest, none] = rowsOf([
      [d.chrome, 'Docs - Google Chrome - Me (work.example)'],
      [d.chrome, 'News - Audio playing - Google Chrome - Me (Person)'],
      [d.chrome, 'Mail - Google Chrome - Me (Plain)'],
      [d.chrome, 'Secret - Google Chrome (Incognito)'],
      [d.chrome, 'Alone - Google Chrome'],
    ]);
    assert.deepEqual([work.title, work.emblem.text, work.emblem.color], ['Docs', 'work', '#0b57d0']);
    assert.deepEqual([own.title, own.emblem.text], ['News', 'personal']);
    assert.notEqual(own.emblem.ink, work.emblem.ink);
    assert.deepEqual([plain.title, plain.emblem.text], ['Mail', 'Plain']);
    assert.deepEqual([guest.title, guest.emblem.text], ['Secret', 'Incognito']);
    assert.deepEqual([none.title, none.emblem], ['Alone', undefined]);
  });

  await test('Chrome: a window that loses its title keeps its last; a closed one is forgotten', () => {
    const rows = loadRows();
    const titleOf = (title) => rows.build(list([d.chrome, title]), 'dark', NO_SESSIONS).get(1).title;
    assert.equal(titleOf(''), 'Google Chrome');
    assert.equal(titleOf('Docs - Google Chrome'), 'Docs');
    assert.equal(titleOf(''), 'Docs');
    assert.equal(titleOf('Google Chrome'), 'Docs');
    rows.build([], 'dark', NO_SESSIONS);
    assert.equal(titleOf(''), 'Google Chrome');
  });

  await test('Ghostty: the machine as an Emblem or a tag, the bell as a symbol, tmux unwrapped', () => {
    const [colored, tagged, bell, plain] = rowsOf([
      [GHOSTTY, '(vm) [api]'],
      [GHOSTTY, '(other) make'],
      [GHOSTTY, '🔔 (vm) [api]'],
      [GHOSTTY, 'vim [draft] notes'],
    ]);
    assert.deepEqual([colored.title, colored.emblem.text, colored.tags], ['api', 'vm', []]);
    assert.deepEqual([tagged.title, tagged.tags, tagged.emblem], ['make', [{ text: 'other' }], undefined]);
    assert.deepEqual([bell.title, bell.status.text], ['api', 'bell']);
    assert.deepEqual([plain.title, plain.status], ['vim [draft] notes', undefined]);
  });

  await test('Rex: the session, marked with its machine once that is known', () => {
    const machines = (label) => ({ api: ['vm'], twice: ['mbp', 'vm'] })[label] ?? [];
    const [api, twice, unknown] = rowsOf(
      [
        [REX, 'make - api'],
        [REX, 'vim - twice'],
        [REX, 'sh - new'],
      ],
      { machines },
    );
    assert.deepEqual([api.title, api.emblem.text], ['api', 'vm']);
    assert.deepEqual([twice.title, twice.tags], ['twice', [{ text: 'mbp / vm' }]]);
    assert.deepEqual([unknown.title, unknown.tags, unknown.emblem], ['new', [], undefined]);
  });

  await test('Slack, Zathura, a minimized window and one with no title', () => {
    const [slack, bare, paper, named, small, untitled] = rowsOf([
      [d.slack, 'general - Acme - Slack'],
      [d.slack, 'Slack'],
      [VIEWER, '~/papers/a b.pdf'],
      [VIEWER, 'Zathura'],
      [d.app('com.apple.finder', 'Finder'), 'Home', true],
      [d.app('com.apple.finder', 'Finder'), ''],
    ]);
    assert.deepEqual(
      [slack, bare, paper, named].map((row) => row.title),
      ['general - Acme', 'Slack', 'a b.pdf', 'Zathura'],
    );
    assert.deepEqual([small.title, small.detail], ['Home', 'minimized']);
    assert.equal(untitled.title, 'Finder');
    assert.deepEqual([small.icon, small.fallbackIcon], ['dark:com.apple.finder', 'fallback:com.apple.finder']);
  });

  const logs = [];
  const errors = [];
  const loadSessions = (paths = { [REX.bundleID]: '/Applications/Rex.app' }) => {
    logs.length = 0;
    errors.length = 0;
    return ui
      .load('rex_sessions.js', { paths })
      .create({ log: (line) => logs.push(line), report: (err) => errors.push(err.message) });
  };
  const labels = (...names) => JSON.stringify({ sessions: names.map((label) => ({ label })) });
  const hosts = (...names) => JSON.stringify({ hosts: names.map((label) => ({ host: { label, endpoints: [] } })) });
  const start = async (sessions) => {
    sessions.flush();
    await settled();
    running('machine_name.sh').finish(0, 'mbp\n');
    await settled();
    running('hosts --json').finish(0, hosts('vm', 'gpu'));
    await settled();
  };

  await test('Rex sessions: every server is asked, and marks from the next opening', async () => {
    const sessions = loadSessions();
    sessions.flush();
    assert.equal(world.tasks.length, 0);
    assert.deepEqual(sessions.machines('api'), []);
    await start(sessions);
    running('-S vm').finish(0, labels('api', 'both'));
    running('-S gpu').finish(255, '', 'no route');
    world.tasks.find((one) => one.running).finish(0, labels('both'));
    await settled();
    assert.deepEqual([sessions.machines('api'), sessions.machines('both')], [['vm'], ['mbp', 'vm']]);
    assert(logs.some((line) => line.includes('no route')));
    assert.deepEqual(errors, []);

    const asked = world.tasks.length;
    sessions.flush();
    assert.equal(world.tasks.length, asked);
    sessions.machines('new');
    sessions.flush();
    await settled();
    assert(world.tasks.length > asked);
  });

  await test("Rex sessions: this Mac's server failing, an odd list or no app is alerted", async () => {
    for (const [out, code] of [
      ['', 1],
      ['{"sessions":[{}]}', 0],
      ['nope', 0],
    ]) {
      const sessions = loadSessions();
      sessions.machines('api');
      await start(sessions);
      running('-S vm').finish(0, labels());
      running('-S gpu').finish(0, labels());
      world.tasks.find((one) => one.running).finish(code, out);
      await settled();
      assert.equal(errors.length, 1);
    }
    const sessions = loadSessions({});
    sessions.machines('api');
    await sessions.flush();
    assert.match(errors[0], /knows no app/);
  });

  await test('icons: asked for once, one run at a time, again after a failed one', async () => {
    const ready = [];
    const icons = ui.load('hud_icons.js', { noIcon: 'none' }).create({
      px: 28,
      log: () => {},
      report: (err) => ready.push(err.message),
      onReady: (urls) => ready.push(urls),
    });
    assert.equal(icons.icon('dark', 'a'), null);
    icons.flush();
    assert.equal(icons.icon('dark', 'a'), null);
    icons.icon('dark', 'b');
    icons.flush();
    await settled();
    assert.equal(world.tasks.length, 1);
    assert.deepEqual(world.tasks[0].args, ['28', 'a']);
    world.tasks[0].timeOut();
    await settled();
    assert.match(ready[0], /took over 20 s/);
    assert.deepEqual(world.tasks[1].args, ['28', 'b']);
    world.tasks[1].finish(0, '{"light:b":"L","dark:b":"D"}');
    await settled();
    assert.equal(icons.icon('dark', 'b'), 'D');
    icons.icon('dark', 'a');
    icons.flush();
    await settled();
    assert.deepEqual(world.tasks[2].args, ['28', 'a']);
    assert.equal(icons.fallback('none'), null);
  });

  finish();
}

void main();
