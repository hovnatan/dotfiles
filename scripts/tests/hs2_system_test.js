// Hammerspoon 2's modules that follow the system, against doubles: force_us_layout.js,
// mpv_night_shift.js, and run.js under them.
const assert = require('node:assert/strict');
const { repo, test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const { world, settled, tell } = d;

const US = 'com.apple.keylayout.US';
const CAMPO = 'com.apple.campo';
const MPV = 'io.mpv';

const spotlight = () => {
  const watcher = world.watched.findLast((other) => other.pid === world.running[CAMPO]);
  assert.equal(watcher.name, 'AXFocusedWindowChanged');
  watcher.fn();
};
const layout = (setup) => d.load('force_us_layout.js', { running: { [CAMPO]: 10 }, ...setup });

const verbs = () => world.tasks.map((task) => task.args[0]).join(' ');
const mpv = (setup) => d.load('mpv_night_shift.js', setup);
const launch = (event = 'didLaunch') => {
  world.running[MPV] = 1;
  tell(event, { bundleID: MPV });
};
const gone = () => {
  world.running = {};
};
const tick = async () => {
  d.runTimers(2);
  await settled();
};
const ended = async (n, ...result) => {
  world.tasks[n].finish(...result);
  await settled();
};
const checks = () => world.timers.filter((timer) => timer.seconds === 2).length;

async function main() {
  await test('Spotlight opening switches the layout, once', () => {
    layout();
    spotlight();
    spotlight();
    assert.deepEqual([world.layout, world.layoutSets], [US, 1]);
  });

  await test('a restarted campo is watched from the next app switch', () => {
    layout();
    world.running[CAMPO] = 20;
    tell('didActivate');
    tell('didActivate');
    assert.equal(world.watched.length, 2);
    spotlight();
    assert.equal(world.layout, US);
  });

  await test('a campo that is not running is logged, and picked up once it is', () => {
    layout({ running: {} });
    assert(d.logged('com.apple.campo is not running; looking again at the next app switch'));
    world.running[CAMPO] = 30;
    tell('didActivate');
    spotlight();
    assert.deepEqual([world.layout, world.alerts], [US, []]);
  });

  await test('a refused layout is alerted', () => {
    layout({ refuseLayout: true });
    spotlight();
    assert.match(world.alerts.join(), /refused/);
  });

  await test('mpv not open at load: nothing runs, no check is armed', () => {
    mpv();
    assert.deepEqual([verbs(), checks()], ['', 0]);
  });

  await test('mpv open at load: off at once, and the checks run', async () => {
    mpv({ running: { [MPV]: 1 } });
    assert.equal(world.tasks[0].path, `${repo}/scripts/macos/night_shift.swift`);
    await ended(0, 0, 'already off\n');
    assert(d.logged('off (mpv open at load): already off'));
    await tick();
    assert.equal(verbs(), 'off');
    gone();
    await tick();
    assert.equal(verbs(), 'off resume');
  });

  await test('a launch turns off at the first check, once, and no mpv left resumes', async () => {
    mpv();
    launch('willLaunch');
    launch();
    assert.deepEqual([verbs(), checks()], ['', 1]);
    await tick();
    await ended(0, 0, 'was on: turned off\n');
    await tick();
    await tick();
    assert.equal(verbs(), 'off');
    gone();
    await tick();
    assert.equal(verbs(), 'off resume');
    await ended(1, 0, 'turned on\n');
    assert.deepEqual([checks(), world.alerts], [0, []]);
    launch();
    await tick();
    assert.equal(verbs(), 'off resume off');
  });

  await test('an mpv gone before the first check runs nothing', async () => {
    mpv();
    launch();
    gone();
    await tick();
    assert.deepEqual([verbs(), checks()], ['', 0]);
    assert(d.logged('left alone: mpv was gone within 2 s of its launch'));
  });

  await test('another app launching arms no check', () => {
    mpv();
    tell('didLaunch', { bundleID: 'com.google.Chrome' });
    tell('willLaunch', undefined);
    assert.equal(checks(), 0);
  });

  await test('of several asked for while one runs, the last alone follows', async () => {
    mpv();
    launch();
    await tick();
    gone();
    await tick();
    launch();
    await tick();
    gone();
    await tick();
    assert.equal(verbs(), 'off');
    await ended(0, 0, 'already off\n');
    assert.equal(verbs(), 'off resume');
    await ended(1, 0, 'left off\n');
    assert.equal(verbs(), 'off resume');
  });

  await test('a script that fails, hangs or does not start is alerted, and the next one runs', async () => {
    for (const [end, said] of [
      [() => world.tasks[0].finish(1, '', 'no class CBBlueLightClient\n'), /exit 1.*no class CBBlueLightClient/s],
      [() => world.tasks[0].timeOut(), /took over 30 s/],
      [() => world.tasks[0].finish(0, null), /not UTF-8/],
      [null, /could not be started/],
    ]) {
      mpv({ startFails: end === null });
      launch();
      await tick();
      end?.();
      await settled();
      assert.equal(world.alerts.length, 1);
      assert.match(world.alerts[0], said);
      gone();
      await tick();
      assert.equal(verbs(), 'off resume');
      assert.deepEqual(Object.keys(world.files).length, 0, 'its output files are left');
    }
  });

  finish();
}

void main();
