// Hammerspoon 2's appearance.js with appearance_hosts.js, against doubles. That ssh
// reaches a host and exits 255 when it does not is checked by hand.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const { world, settled, tell } = d;

const CLI = '/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex';
const VM = 'ssh://vm';
const BOX = 'ssh://me@box:2200';
const UNREACHED = 'ssh: connect to host vm port 22: Operation timed out\r\n';

const hosts = (...endpoints) =>
  JSON.stringify({ hosts: endpoints.map((list) => ({ host: { label: 'a label', endpoints: [list].flat() } })) });

const load = (setup) =>
  d.load('appearance.js', { paths: { 'com.superlogical.rex': '/Applications/Rex.app/' }, ...setup });

const isHere = (task) => task.path.endsWith('/appearance.sh');
const isList = (task) => task.path === CLI;
const isOn = (endpoint, mode) => (task) =>
  task.path === '/usr/bin/ssh' && task.args.at(-2) === endpoint && task.args.at(-1).includes(`appearance.sh ${mode}'`);

const count = (which) => world.tasks.filter(which).length;
function running(which) {
  const found = world.tasks.filter((task) => task.running && which(task));
  assert.equal(found.length, 1, `${found.length} of ${which} run`);
  return found[0];
}
const end = async (which, ...result) => {
  running(which).finish(...result);
  await settled();
};

async function turn(style) {
  world.style = style;
  tell('interfaceStyle');
  d.runTimers(0.5);
  await settled();
  await end(isHere, 0);
}
const listed = (out = hosts(VM)) => end(isList, 0, out);
const retries = () => world.timers.filter((timer) => timer.seconds === 60).length;
async function later() {
  assert.equal(retries(), 1, 'retries waiting');
  d.runTimers(60);
  await settled();
}

async function main() {
  await test('a switch runs the script here and on every host', async () => {
    load();
    await turn('dark');
    assert.deepEqual(running(isList).args, ['--autostart=false', '--timeout', '5s', 'hosts', '--json']);
    await listed(hosts(VM, ['https://box.example', BOX]));
    const ssh = running(isOn(VM, 'dark'));
    assert.equal(ssh.args.at(-1), `sh -c '[ "$(uname)" = Darwin ] || exec ~/.dotfiles/scripts/appearance.sh dark'`);
    assert(ssh.args.includes('-oBatchMode=yes'), 'ssh must not wait for a password');
    await end(isOn(BOX, 'dark'), 0);
    await end(isOn(VM, 'dark'), 0);
    assert.deepEqual([retries(), world.alerts], [0, []]);
    await turn('light');
    await listed(hosts(VM, BOX));
    running(isOn(VM, 'light'));
    running(isOn(BOX, 'light'));
  });

  await test('an appearance already applied runs nothing, as after a wake', async () => {
    load();
    await turn('dark');
    tell('systemDidWake');
    d.runTimers(0.5);
    await settled();
    assert.equal(count(isHere), 1);
    assert(d.logged('dark already (wake)'));
  });

  await test('a switch while the script runs is taken up after it', async () => {
    load({ style: 'dark' });
    d.runTimers(0.5);
    world.style = 'light';
    tell('interfaceStyle');
    d.runTimers(0.5);
    assert.equal(count(isHere), 1);
    await end(isHere, 0);
    d.runTimers(0.5);
    assert.deepEqual(running(isHere).args, ['light']);
  });

  await test('a script that fails here is alerted', async () => {
    load();
    d.runTimers(0.5);
    await end(isHere, 3, '', 'boom');
    assert.match(world.alerts.join(), /appearance\.sh light failed \(exit 3\): boom/);
  });

  await test('a host that is not reached is asked until it answers, the others not again', async () => {
    load();
    await turn('dark');
    await listed(hosts(VM, BOX));
    await end(isOn(VM, 'dark'), 255, '', UNREACHED);
    assert.equal(retries(), 0, 'no retry while another host is being told');
    await end(isOn(BOX, 'dark'), 0);
    for (const code of [255, 255, 0]) {
      await later();
      await listed(hosts(VM, BOX));
      await end(isOn(VM, 'dark'), code, '', code ? UNREACHED : '');
    }
    assert.deepEqual([retries(), count(isOn(VM, 'dark')), count(isOn(BOX, 'dark'))], [0, 4, 1]);
    assert.deepEqual(world.alerts, []);
  });

  await test('a host that stays off is logged when it goes, at a new error and when it is back', async () => {
    load();
    await turn('dark');
    for (const [code, err] of [
      [255, UNREACHED],
      [255, UNREACHED],
      [255, 'ssh: Could not resolve hostname vm\r\n'],
      [0, ''],
    ]) {
      if (retries()) await later();
      await listed();
      await end(isOn(VM, 'dark'), code, '', err);
    }
    assert.deepEqual(
      world.logged.filter((line) => line.includes(VM)).map((line) => line.slice(25)),
      [
        'ssh://vm not reached, asked every 60 s: ssh: connect to host vm port 22: Operation timed out',
        'ssh://vm not reached, asked every 60 s: ssh: Could not resolve hostname vm',
        'ssh://vm: dark',
      ],
    );
  });

  await test('a switch while a retry waits replaces it', async () => {
    load();
    await turn('dark');
    await listed();
    await end(isOn(VM, 'dark'), 255, '', UNREACHED);
    await turn('light');
    assert.equal(retries(), 0);
    await listed();
    await end(isOn(VM, 'light'), 0);
    assert.equal(count(isOn(VM, 'dark')), 1);
  });

  await test('a switch while a host is being told waits for it, so the last one lands last', async () => {
    load();
    await turn('dark');
    await listed();
    await turn('light');
    assert.equal(count(isList), 1);
    await end(isOn(VM, 'dark'), 0);
    await listed();
    await end(isOn(VM, 'light'), 0);
    assert.deepEqual([count(isList), retries()], [2, 0]);
  });

  await test('a host lost while it was told is told again, even of the mode it had before', async () => {
    load();
    await turn('dark');
    await listed();
    await end(isOn(VM, 'dark'), 0);
    await turn('light');
    await listed();
    await end(isOn(VM, 'light'), 255, '', UNREACHED);
    await turn('dark');
    await listed();
    running(isOn(VM, 'dark'));
  });

  await test('no Rex server, as at login, is retried and not alerted', async () => {
    load();
    await turn('dark');
    await end(isList, 4, '', 'Error: no Rex server is running\n');
    assert.deepEqual(world.alerts, []);
    await later();
    await listed();
    running(isOn(VM, 'dark'));
  });

  await test('a script that fails on a host is alerted, and tried again at the next switch alone', async () => {
    load();
    await turn('dark');
    await listed();
    await end(isOn(VM, 'dark'), 127, '', 'sh: not found\n');
    assert.match(world.alerts.join(), /ssh:\/\/vm failed \(exit 127\)/);
    assert.equal(retries(), 0);
    await turn('light');
    await listed();
    running(isOn(VM, 'light'));
  });

  await test('an ssh that hangs, or does not start, is alerted and retried, the other hosts told', async () => {
    for (const startFails of [false, true]) {
      load();
      await turn('dark');
      world.startFails = startFails;
      await listed(hosts(VM, BOX));
      if (!startFails) running(isOn(VM, 'dark')).timeOut();
      await end(isOn(BOX, 'dark'), 0);
      assert.equal(world.alerts.length, 1);
      await later();
      await listed(hosts(VM, BOX));
      running(isOn(VM, 'dark'));
    }
  });

  await test('a host list that fails or is not one is alerted, and the next switch asks again', async () => {
    for (const answer of [
      [1, '', 'Error: boom\n'],
      [0, 'nonsense'],
      [0, '{"hosts":[{"host":{}}]}'],
    ]) {
      load();
      await turn('dark');
      await end(isList, ...answer);
      assert.deepEqual([world.alerts.length, retries()], [1, 0]);
      await turn('light');
      await listed();
      running(isOn(VM, 'light'));
    }
  });

  await test('a host with no ssh endpoint is logged and left out', async () => {
    load();
    await turn('dark');
    await listed(hosts('https://box.example'));
    assert.equal(world.tasks.length, 2);
    assert(world.logged.some((line) => line.includes('no ssh endpoint')));
  });

  await test('a Mac without Rex is alerted, and still turns itself', async () => {
    load({ paths: {} });
    await turn('dark');
    assert(d.logged('appearance.sh dark: done'));
    assert.match(world.alerts.join(), /com\.superlogical\.rex/);
  });

  finish();
}

void main();
