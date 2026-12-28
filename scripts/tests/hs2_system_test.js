// Hammerspoon 2's force_us_layout.js, night_shift.js and run.js, against doubles.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { world, tell } = d;

const US = 'com.apple.keylayout.US';
const CAMPO = 'com.apple.campo';

const spotlight = () => {
  const watcher = world.watched.findLast((other) => other.pid === world.running[CAMPO]);
  assert.equal(watcher.name, 'AXFocusedWindowChanged');
  watcher.fn();
};
const layout = (setup) => d.load('force_us_layout.js', { running: { [CAMPO]: 10 }, ...setup });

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

  await test('Night Shift: a toast says what the script did', async () => {
    const toggled = ui.load('night_shift.js').toggle();
    assert.match(world.tasks[0].path, /\/scripts\/macos\/night_shift\.swift$/);
    assert.deepEqual(world.tasks[0].args, ['toggle']);
    world.tasks[0].finish(0, 'turned off\n');
    await toggled;
    assert.deepEqual(ui.toasts(), ['Night Shift turned off']);
  });

  await test('a command that fails, hangs or does not start throws, and leaves no files', async () => {
    for (const [end, said] of [
      [(task) => task.finish(1, '', 'no such app\n'), /open failed \(exit 1\): no such app/],
      [(task) => task.timeOut(), /open took over 30 s/],
      [(task) => task.finish(0, null), /not UTF-8/],
      [null, /could not be started/],
    ]) {
      const { must } = d.load('run.js', { startFails: end === null });
      const result = must('/usr/bin/open', ['-a', 'Mail'], { label: 'open', timeout: 30 });
      end?.(world.tasks[0]);
      await assert.rejects(result, said);
      assert.deepEqual(world.files, {});
    }
  });

  finish();
}

void main();
