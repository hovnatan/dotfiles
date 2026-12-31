// The names given to Chrome's windows (Window > Name Window), which its extension API
// neither tells nor sets: AppleScript does both, by the window id extensions see too.
//
//   const names = require('./chrome_names.js').create(failure, log);
//   names.request(id, name)  asks to read them, or to name one first -> { ok, ticket }
//   names.result(ticket)     -> { ok, ended, error, windows: [{ id, name }] }
//
// Both throw where what they are given is wrong. The runs go one at a time in the order
// asked, so what was read is never older than the last name set. Each is an osascript of
// its own, which can be ended: hs.osascript takes no timeout.
const chrome = require('./chrome.js');
const { CHANGE_TIMEOUT } = require('./chrome_names_contract.js');
const { run } = require('./run.js');

// Reads wait long enough to answer macOS's Automation prompt. Renames expire sooner, so a
// load() that rolled back never has a late rename land afterwards.
const READ_TIMEOUT = 180;
const MAX_NAME_BYTES = 200;
const MAX_KEPT_TICKETS = 256;
const ASKING = 'Is macOS asking whether Hammerspoon 2 may control Chrome?';

// Prints [["1234", "gsuite"], ...]. Asking a Chrome that is not running for its windows
// would start it.
const SCRIPT = `
function run([id, name]) {
  const chrome = Application("${chrome.BUNDLE_ID}");
  if (!chrome.running()) return "[]";
  if (id !== undefined) chrome.windows.byId(id).givenName = name;
  return JSON.stringify(chrome.windows().map((w) => [w.id(), w.givenName()]));
}
`;

const byteLength = (text) => unescape(encodeURIComponent(text)).length;
const labelFor = (change) => (change ? `naming Chrome window ${change.id}` : "reading Chrome's window names");

function parse({ code, out, err }) {
  if (code !== 0) {
    throw new Error(
      `osascript exit ${code}: ${err.trim()}. If it is not authorized: System Settings > ` +
        'Privacy & Security > Automation > Hammerspoon 2 > Google Chrome',
    );
  }
  return JSON.parse(out)
    .filter(([, name]) => name !== '')
    .map(([id, name]) => ({ id: Number(id), name }));
}

function create({ guarded, report }, log) {
  // Tells a ticket from one given before a reload, where the count starts over.
  const generation = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
  const tickets = new Map(); // ticket -> { ticket, change, deadline, done, error }
  let windows = [];
  let queue = [];
  let running = false;
  let asked = 0;

  function finish(entry, error) {
    entry.done = true;
    entry.error = error && `Chrome's window names: ${error}`;
    const ended = [...tickets.values()].filter((other) => other.done);
    for (const old of ended.slice(0, -MAX_KEPT_TICKETS)) tickets.delete(old.ticket);
  }

  const secondsLeft = (entry) => (entry.deadline === null ? READ_TIMEOUT : entry.deadline - Date.now() / 1000);

  const isExpired = (entry) => secondsLeft(entry) <= 0;

  function giveUp(entry) {
    queue = queue.filter((other) => other !== entry);
    finish(entry, `${labelFor(entry.change)} took over ${CHANGE_TIMEOUT} s while waiting. ${ASKING}`);
  }

  async function runOne(entry) {
    const { change } = entry;
    const label = labelFor(change);
    try {
      const args = ['-l', 'JavaScript', '-e', SCRIPT, ...(change ? [String(change.id), change.name] : [])];
      const timeout = Math.max(1, Math.ceil(secondsLeft(entry)));
      windows = parse(await run('/usr/bin/osascript', args, { label, timeout }));
      log(change ? `named window ${change.id} ${JSON.stringify(change.name)}` : 'read window names');
      finish(entry);
    } catch (error) {
      finish(entry, `${error.message}${error.message.includes('took over') ? `. ${ASKING}` : ''}`);
      report(error);
    }
  }

  async function runAll() {
    if (running) return;
    running = true;
    while (queue.length > 0) {
      const entry = queue[0];
      if (isExpired(entry)) {
        giveUp(entry);
        continue;
      }
      queue.shift();
      await runOne(entry);
    }
    running = false;
  }

  function ask(change) {
    const last = queue.at(-1);
    if (last && !last.change && !change) return last.ticket;
    asked += 1;
    const deadline = change ? Date.now() / 1000 + CHANGE_TIMEOUT : null;
    const entry = { ticket: `${generation}-${asked}`, change, deadline, done: false };
    tickets.set(entry.ticket, entry);
    queue.push(entry);
    guarded(runAll);
    return entry.ticket;
  }

  function request(id, name) {
    if (id === undefined && name === undefined) return { ok: true, ticket: ask(null) };
    if (!Number.isInteger(id)) throw new Error('names.window must be a window id');
    // biome-ignore lint/suspicious/noControlCharactersInRegex: they are what is refused
    if (!name || byteLength(name) > MAX_NAME_BYTES || /[\x00-\x1f\x7f]/.test(name)) {
      throw new Error(`a window's name must be one line of 1 to ${MAX_NAME_BYTES} bytes`);
    }
    return { ok: true, ticket: ask({ id, name }) };
  }

  function result(ticket) {
    const entry = tickets.get(ticket);
    if (!entry) throw new Error(`unknown names ticket ${JSON.stringify(ticket)} (Hammerspoon may have reloaded)`);
    if (queue.includes(entry) && isExpired(entry)) giveUp(entry);
    if (!entry.done) return { ok: true, ended: false };
    return { ok: true, ended: true, error: entry.error, windows };
  }

  return { request, result };
}

module.exports = { create };
