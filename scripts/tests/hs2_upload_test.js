// Hammerspoon 2's ghostty_upload.js and ssh_target.js: Ctrl-V with an image on the
// clipboard, from the key to the path typed into the terminal. The picker is stood in for.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const ui = require('./hs2_ui_doubles.js');
const { running, settled, world } = d;
const { toasts } = ui;

const GHOSTTY = { ...d.app('com.mitchellh.ghostty', 'Ghostty'), pid: 60 };
const FISH = '  100   99 Ss   -fish\n';
const SSH = `${FISH}  300  100 S+   ssh -p 2222 devbox\n`;
const HEADER = [...Array(16).fill(0), 0, 0, 7, 128, 0, 0, 4, 56];

let picker;
let asked;

async function pressCtrlV(setup = {}) {
  asked = [];
  picker = null;
  ui.load('ghostty_upload.js', {
    front: GHOSTTY,
    clipboard: ['public.png'],
    png: HEADER,
    onScript: (source) => ({
      success: true,
      result: source.includes('focused terminal') ? 'term-1\n/dev/ttys003' : '',
    }),
    stubs: {
      'picker.js': {
        create(on) {
          picker = on;
          return {
            show(rows) {
              if (world.pickerFails) throw new Error('page still loading');
              asked.push(rows);
            },
          };
        },
      },
    },
    ...setup,
  });
  const swallowed = ui.key('v', ['ctrl']);
  d.runTimers(0);
  await settled();
  return swallowed;
}
const answer = async (what, ...result) => {
  running(what).finish(...result);
  await settled();
};
const typed = () => world.scripts.filter((source) => source.includes('input text'));
const sentOn = () => world.scripts.filter((source) => source.includes('send key'));
const pngs = () => Object.keys(world.files).filter((file) => file.endsWith('.png'));

async function main() {
  await test('its tap runs only with Ghostty in front', async () => {
    await pressCtrlV({ front: d.chrome });
    assert(!world.taps[0].running);
    d.tell('didActivate', GHOSTTY);
    assert(world.taps[0].running);
    d.tell('didActivate', d.chrome);
    assert(!world.taps[0].running);
  });

  await test('with no image, or only the icon of a copied file, the key is left alone', async () => {
    assert.equal(await pressCtrlV({ clipboard: ['public.utf8-plain-text'] }), false);
    assert.equal(await pressCtrlV({ clipboard: ['public.file-url', 'public.tiff'] }), false);
    assert.equal(world.scripts.length, 0);
  });

  await test('other modifiers are left alone, a held key asks once', async () => {
    assert(await pressCtrlV());
    assert(ui.key('v', ['ctrl']));
    d.runTimers(0);
    assert(!ui.key('v', ['ctrl', 'shift']));
    assert(!ui.key('v', ['cmd']));
    assert.equal(world.scripts.length, 1);
    assert(!ui.key('v', ['ctrl'], 'keyUp'));
    ui.key('v', ['ctrl']);
    d.runTimers(0);
    assert.equal(world.scripts.length, 2);
  });

  await test('a local session gets its Ctrl-V, unasked', async () => {
    await pressCtrlV();
    await answer('/bin/ps', 0, `${FISH}  200  100 S+   vim notes\n`);
    assert.equal(sentOn().length, 1);
    assert.match(sentOn()[0], /to terminal id "term-1"/);
    assert.deepEqual([asked, pngs()], [[], []]);
  });

  await test('an ssh session: asked, uploaded over the same settings, the path typed', async () => {
    await pressCtrlV();
    await answer('/bin/ps', 0, SSH);
    assert.equal(asked[0][0].title, 'Upload image to devbox');
    assert.match(asked[0][0].detail, /^1920x1080 PNG \(/);
    picker.onPick('upload');
    await settled();
    assert.deepEqual(toasts(), ['Uploading image to devbox...']);
    const task = running('devbox');
    assert(task.args.join(' ').includes('-p 2222 -- devbox'));
    task.finish(0, 'motd\n/home/me/screenshots/20261225_120000.png\n');
    await settled();
    assert.match(typed()[0], /input text "\/home\/me\/screenshots\/20261225_120000\.png" to terminal id "term-1"/);
    assert.deepEqual(pngs(), []);
    assert.match(toasts()[0], /^Pasted devbox:/);
  });

  await test('ssh inside a local tmux is found by its pane; cancelled, or sent on', async () => {
    const throughTmux = async () => {
      await pressCtrlV();
      await answer('ttys003', 0, `${FISH}  150  100 S+   /nix/bin/tmux -L claude attach\n`);
      assert(running('list-clients').args.join(' ').includes('-L claude list-clients'));
      await answer('list-clients', 0, '/dev/ttys003\t/dev/ttys012\n');
      await answer('ttys012', 0, SSH);
      assert.equal(asked.length, 1);
    };
    await throughTmux();
    picker.onCancel();
    assert.deepEqual([pngs(), sentOn(), typed()], [[], [], []]);
    await throughTmux();
    picker.onPick('send');
    await settled();
    assert.deepEqual([pngs(), sentOn().length], [[], 1]);
  });

  await test('an upload that fails or takes too long is alerted, and types nothing', async () => {
    for (const [end, message] of [
      [(task) => task.finish(255, '', 'Permission denied'), /upload to devbox failed \(exit 255\): Permission denied/],
      [(task) => task.finish(0, 'no path'), /unexpected output from devbox/],
      [(task) => task.timeOut(), /took over 30 s/],
    ]) {
      await pressCtrlV();
      await answer('/bin/ps', 0, SSH);
      picker.onPick('upload');
      await settled();
      end(running('devbox'));
      await settled();
      assert.match(world.alerts[0], message);
      assert.deepEqual([typed(), pngs(), toasts()], [[], [], []]);
    }
  });

  await test('Ghostty refusing the script is alerted, and so is a picker that cannot open', async () => {
    await pressCtrlV({ onScript: () => ({ success: false, raw: { error: 'not allowed' } }) });
    assert.match(world.alerts[0], /could not ask Ghostty.*not allowed/);
    await pressCtrlV({ pickerFails: true });
    await answer('/bin/ps', 0, SSH);
    assert.match(world.alerts[0], /page still loading/);
    assert.deepEqual(pngs(), []);
  });

  await test('a reload while it asks leaves no file behind', async () => {
    await pressCtrlV();
    await answer('/bin/ps', 0, SSH);
    assert.equal(pngs().length, 1);
    hs.onShutdown();
    assert.deepEqual(pngs(), []);
  });

  const ssh = require(`${d.config}/ssh_target.js`);
  const target = (args) => ssh.findSsh(ssh.foreground(`  1  0 S+  ${args}\n`));

  await test('the host, and the settings that say how to connect, are kept', () => {
    assert.deepEqual(target('ssh -t devbox tmux attach -t main'), {
      destination: 'devbox',
      displayHost: 'devbox',
      sshArgs: [],
    });
    const long =
      '/usr/bin/ssh -4 -tp2222 -l alice -i /keys/id -J bastion -L 8080:localhost:8080 ' +
      '-o Port=2222 -o RemoteCommand=tmux -- myvm echo hi';
    assert.equal(target(long).displayHost, 'alice@myvm');
    assert.equal(target(long).sshArgs.join(' '), '-4 -p 2222 -l alice -i /keys/id -J bastion -o Port=2222');
    assert.equal(target('ssh ssh://bob@box.example:2200').displayHost, 'bob@box.example:2200');
  });

  await test('forwarders, tunnels, control commands and background jobs are no session', () => {
    for (const args of ['ssh -W [t]:22 bastion', 'ssh -N -L 1:h:1 box', 'ssh -O check box', 'ssh -G box', 'vim ssh']) {
      assert.equal(target(args), null, args);
    }
    const list = '200 100 S  ssh bg\n300 100 S+ ssh -J jump target\n301 300 S+ ssh -W [target]:22 jump\n';
    assert.equal(ssh.findSsh(ssh.foreground(list)).destination, 'target');
  });

  await test("a pane is found by its client, and the upload's answer checked", () => {
    const clients = '/dev/ttys000\t/dev/ttys012\n/dev/ttys001\t/dev/ttys015\n';
    assert.equal(ssh.paneTty(clients, '/dev/ttys000'), '/dev/ttys012');
    assert.equal(ssh.paneTty(clients, '/dev/ttys999'), null);
    assert.equal(ssh.uploadedPath('motd\n/home/me/a.png\r\n'), '/home/me/a.png');
    assert.deepEqual(['not a path\n', '/home/me/foo.txt\n'].map(ssh.uploadedPath), [null, null]);
    assert.throws(() => ssh.uploadArgs({ sshArgs: [], destination: 'x' }, '$(rm).png'), /invalid screenshot name/);
  });

  finish();
}

void main();
