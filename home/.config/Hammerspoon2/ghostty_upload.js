// Ctrl-V in Ghostty with an image on the clipboard, in an ssh session: asks, uploads the
// image to the host (as home/.config/fish/functions/rshot.fish does) and types its path.
//
//   Ctrl-V in Ghostty
//     no image on the clipboard  --> unchanged
//     an image                   --> swallowed, the focused terminal looked at:
//       a local session          --> Ctrl-V sent to that terminal
//       an ssh session, direct   --> the picker:
//       or in a local tmux             Upload      --> <host>:~/screenshots/<UTC>.png, its path typed
//                                      Send Ctrl-V --> sent to that terminal
//                                      Esc, or the focus lost --> nothing
const ghostty = require('./ghostty.js');
const picker = require('./picker.js');
const { must, run } = require('./run.js');
const shortcuts = require('./shortcuts.js');
const ssh = require('./ssh_target.js');
const { create: createTap, keycode, modsOf } = require('./tap.js');
const toast = require('./toast.js');

const events = require('./event_log.js');
const log = events.create('ghostty_upload');
const failure = require('./failure.js').create('ghostty_upload', log);
const { fail, guarded, defer, report } = failure;

const UPLOAD_TIMEOUT = 30;
// tmux, and what ssh's config may run (a ProxyCommand), are not on Hammerspoon's PATH.
const WITH_PATH = 'export PATH="$HOME/.nix-profile/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"; ';
const IMAGES = new Set([
  'public.png',
  'public.tiff',
  'public.jpeg',
  'com.compuserve.gif',
  'org.webmproject.webp',
  'public.heic',
  'public.heif',
]);
const TYPES = hs.eventtap.eventTypes;
const V = keycode('v');

let pending = null; // { terminal, target, png } while the picker asks
let uploading = false;
let vDown = false;

// Finder puts a file's icon beside a copied file's URL: that is no image.
const hasImage = (types) => !types.includes('public.file-url') && types.some((type) => IMAGES.has(type));

const quoted = (text) => {
  if (/[\r\n]/.test(text)) throw new Error('an AppleScript string must be one line');
  return `"${text.replace(/[\\"]/g, '\\$&')}"`;
};

async function tellGhostty(what, ...lines) {
  const source = ['tell application "Ghostty"', ...lines, 'end tell'].join('\n');
  const { success, result, raw } = await hs.osascript.applescript(source);
  if (!success) fail(`could not ${what}: ${JSON.stringify(raw ?? result)}`);
  return String(result ?? '');
}

const sendCtrlV = (terminal) =>
  tellGhostty(
    'pass Ctrl-V to Ghostty',
    ...['press', 'release'].map(
      (action) => `send key "v" action ${action} modifiers "control" to terminal id ${quoted(terminal)}`,
    ),
  );

async function focusedTerminal() {
  const answer = await tellGhostty(
    'ask Ghostty for its focused terminal',
    'set t to focused terminal of selected tab of front window',
    'return (id of t) & linefeed & (tty of t)',
  );
  const [terminal, tty] = answer.split(/\r?\n/);
  if (!terminal || !/^\/dev\/[\w./-]+$/.test(tty ?? '')) fail(`unexpected answer from Ghostty: ${answer}`);
  return { terminal, tty };
}

async function processesOn(tty) {
  const args = ['-ww', '-t', tty.replace('/dev/', ''), '-o', 'pid=,ppid=,stat=,args='];
  const { code, out, err } = await run('/bin/ps', args, { label: 'ps', timeout: 10 });
  // A pane that has just closed has no processes left.
  if (code !== 0) log(`ps on ${tty} exited ${code}: ${err}`);
  return ssh.foreground(out);
}

async function sshTarget(tty) {
  const processes = await processesOn(tty);
  const direct = ssh.findSsh(processes);
  const server = ssh.findTmux(processes);
  if (direct || !server) return direct;
  const list = ['list-clients', '-F', '#{client_tty}\t#{pane_tty}'];
  const args = ['-c', `${WITH_PATH}exec tmux "$@"`, 'sh', ...server, ...list];
  const { code, out, err } = await run('/bin/sh', args, { label: 'tmux list-clients', timeout: 10 });
  if (code !== 0) {
    log(`tmux list-clients exited ${code}: ${err}`);
    return null;
  }
  const pane = ssh.paneTty(out, tty);
  return pane && pane !== tty ? ssh.findSsh(await processesOn(pane)) : null;
}

const removeFile = (path) => hs.fs.exists(path) && hs.fs.deletePath(path);

// Its pixels, from a PNG's header.
function dimensions(bytes) {
  if (!bytes || bytes.length < 24) return '';
  const at = (offset) => [0, 1, 2, 3].reduce((sum, i) => sum * 256 + bytes[offset + i], 0);
  return `${at(16)}x${at(20)} `;
}

// The clipboard's image as a PNG file, { path, detail }; null once it is gone.
function savePng() {
  const image = hs.pasteboard.readImage();
  if (!image) return null;
  const path = `${hs.fs.tempDirectory().replace(/\/$/, '')}/hs2_clipboard_${Date.now()}.png`;
  if (!image.saveToFile(path)) fail('could not save the clipboard image as a PNG');
  const kb = hs.fs.attributes(path).size / 1024;
  const size = kb < 1024 ? `${kb.toFixed(kb < 10 ? 1 : 0)} KB` : `${(kb / 1024).toFixed(1)} MB`;
  return { path, detail: `${dimensions(hs.pasteboard.readBytes('public.png'))}PNG (${size})` };
}

function drop() {
  if (pending) removeFile(pending.png.path);
  pending = null;
}

async function upload({ terminal, target, png }) {
  const name = `${events.stamp()}.png`;
  const host = target.displayHost;
  const notice = toast.show(`Uploading image to ${host}...`, { tone: 'accent', seconds: UPLOAD_TIMEOUT + 5 });
  log(`uploading ${png.detail} to ${host} as ~/screenshots/${name}`);
  uploading = true;
  try {
    const args = ['-c', `${WITH_PATH}exec /usr/bin/ssh "$@" < "$0"`, png.path, ...ssh.uploadArgs(target, name)];
    const out = await must('/bin/sh', args, { label: `upload to ${host}`, timeout: UPLOAD_TIMEOUT });
    const path = ssh.uploadedPath(out);
    if (!path) fail(`unexpected output from ${host}: ${out.trim()}`);
    await tellGhostty(
      `type the path into Ghostty (uploaded to ${host}:${path})`,
      `input text ${quoted(path)} to terminal id ${quoted(terminal)}`,
    );
    log(`uploaded: ${host}:${path}`);
    toast.show(`Pasted ${host}:~/screenshots/${name}`, { tone: 'green' });
  } finally {
    uploading = false;
    notice.close();
    removeFile(png.path);
  }
}

const ask = picker.create({
  onPick(choice) {
    const asked = pending;
    pending = null;
    if (choice === 'upload') {
      upload(asked).catch(report);
      return;
    }
    removeFile(asked.png.path);
    log(`Ctrl-V sent on to ${asked.target.displayHost}`);
    sendCtrlV(asked.terminal).catch(report);
  },
  onCancel() {
    drop();
    log('cancelled');
  },
});

async function onCtrlV() {
  if (uploading) {
    toast.show('An upload is already under way', { tone: 'amber' });
    return;
  }
  const { terminal, tty } = await focusedTerminal();
  const target = await sshTarget(tty);
  const png = target && savePng();
  if (!png) {
    log(`${target ? 'the image is gone' : 'a local session'}: Ctrl-V sent on`);
    await sendCtrlV(terminal);
    return;
  }
  drop();
  pending = { terminal, target, png };
  const host = target.displayHost;
  log(`asking before uploading ${png.detail} to ${host}`);
  try {
    ask.show([
      { id: 'upload', title: `Upload image to ${host}`, detail: `${png.detail} -> ~/screenshots/` },
      { id: 'send', title: 'Send Ctrl+V', detail: `Pass the key through to ${host} without uploading` },
    ]);
  } catch (err) {
    drop();
    throw err;
  }
}

// Whether to swallow the key. Held down it repeats, which v2's events do not say: one
// that has not come up since the last is a repeat.
function onKey(event) {
  if (event.keyCode !== V) return false;
  if (event.code === TYPES.keyUp) {
    vDown = false;
    return false;
  }
  if (modsOf(event) !== 'ctrl' || !hasImage(hs.pasteboard.types())) return false;
  if (!vDown) {
    vDown = true;
    defer(onCtrlV);
  }
  return true;
}

// Runs only with Ghostty in front.
const tap = createTap([TYPES.keyDown, TYPES.keyUp], onKey, failure);
function follow(app) {
  vDown = false;
  if (app?.bundleID === ghostty.BUNDLE_ID) tap.start();
  else tap.stop();
}
hs.application.on('didActivate', (app) => guarded(follow, app));
follow(hs.application.frontmost());

require('./shutdown.js').add(drop);
shortcuts.register({ group: 'Ghostty', keys: '⌃V', desc: 'Upload clipboard image (over SSH)' });
