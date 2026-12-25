// Hammerspoon 2's chrome_names.js through chrome_names_server.js: what the HUD extension
// asks for over HTTP, and how the names are read and set.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const { world, settled } = d;

const NAMES = '[["1","backend"],["2",""]]';
const HEADERS = { origin: 'chrome-extension://abcdefghijklmnop', 'Content-Type': 'application/json' };

const send = (method, path, headers, body) => {
  const answer = world.servers[0].Callback(method, path, headers, body, {});
  return { status: answer.status, ...JSON.parse(answer.body) };
};
const post = (path, data) => send('POST', path, HEADERS, JSON.stringify({ version: 3, ...data }));
const ask = (data) => post('/names', data).ticket;
const result = (ticket) => post('/names/result', { ticket });
const load = () => d.load('chrome_names_server.js');
const end = async (n, ...ended) => {
  world.tasks[n].finish(...ended);
  await settled();
};

async function main() {
  await test('the extension asks for the names, and asks after them until they are read', async () => {
    load();
    const ticket = ask({});
    assert.equal(result(ticket).ended, false);
    await end(0, 0, NAMES);
    assert.deepEqual(result(ticket), { status: 200, ok: true, ended: true, windows: [{ id: 1, name: 'backend' }] });
    assert.equal(world.tasks.length, 1);
  });

  await test('a window is named in its turn, and the names are read after it', async () => {
    load();
    ask({});
    const naming = ask({ window: 1, name: 'a "b"' });
    const after = ask({});
    assert.equal(ask({}), after, 'reads that wait are one');
    assert.deepEqual([world.tasks.length, world.tasks[0].timeout], [1, 180]);
    await end(0, 0, NAMES);
    assert.equal(world.tasks[1].timeout, 8);
    assert.deepEqual(world.tasks[1].args.slice(-2), ['1', 'a "b"'], 'arguments, not script');
    assert.equal(result(naming).ended, false);
    await end(1, 1, '', "Can't get object.");
    assert.match(result(naming).error, /Can't get object\./);
    assert.match(result(naming).error, /Can't get object\./, 'and to another that asks');
    assert.match(world.alerts[0], /Can't get object\./);
    await end(2, 0, NAMES);
    assert.equal(result(after).error, undefined);
  });

  await test('an osascript that does not start, hangs or prints nonsense says why, and the next one runs', async () => {
    load();
    world.startFails = true;
    const unstarted = ask({});
    await settled();
    assert.match(result(unstarted).error, /could not be started/);
    const hung = ask({});
    world.tasks[1].timeOut();
    await settled();
    assert.match(result(hung).error, /took over 180 s\. Is macOS asking/);
    const garbled = ask({});
    await end(2, 0, 'nonsense');
    assert(result(garbled).error);
    const good = ask({});
    await end(3, 0, NAMES);
    assert.equal(result(good).error, undefined);
  });

  await test('a rename that waited 8 s never runs, polled or not; one behind it does', async () => {
    load();
    ask({});
    const polled = ask({ window: 1, name: 'gsuite' });
    const unpolled = ask({ window: 1, name: 'stale' });
    const read = ask({});
    world.now += 8;
    assert.match(result(polled).error, /took over 8 s/);
    await end(0, 0, NAMES);
    assert.match(result(unpolled).error, /took over 8 s/);
    assert.deepEqual([world.tasks.length, world.tasks[1].timeout], [2, 180]);
    await end(1, 0, NAMES);
    assert.equal(result(read).error, undefined);
  });

  await test('a rename that waited 3 s has the 5 s left', async () => {
    load();
    ask({});
    ask({ window: 1, name: 'quick' });
    world.now += 3;
    await end(0, 0, NAMES);
    assert.equal(world.tasks[1].timeout, 5);
  });

  await test('a ticket unknown, or from before a reload, is turned away', async () => {
    load();
    const old = ask({});
    load();
    ask({});
    for (const ticket of [old, 'bogus-1', '']) {
      assert.equal(result(ticket).status, 400);
      assert.match(result(ticket).error, /unknown names ticket/);
    }
    assert.match(result(1).error, /must be a string/);
  });

  await test('what is no window or name is turned away, saying why', () => {
    load();
    for (const [why, data] of [
      ['one line of 1 to 200 bytes', { window: 7, name: 'a\nb' }],
      ['one line of 1 to 200 bytes', { window: 7, name: 'é'.repeat(101) }],
      ['must be one line', { window: 7, name: '' }],
      ["window's name must be", { window: 7 }],
      ['must be a window id', { window: 7.5, name: 'a' }],
      ['names.window must', { name: 'a' }],
      ['unknown field: tab', { tab: 1 }],
      ['unsupported names version: 2', { version: 2 }],
    ]) {
      const answer = post('/names', data);
      assert.equal(answer.status, 400, why);
      assert(answer.error.includes(why), `${why}: ${answer.error}`);
    }
    assert.equal(world.tasks.length, 0);
  });

  await test('a request on another path or method, from a page, or not JSON, is refused', () => {
    load();
    const status = (method, path, headers) => send(method, path, headers, 'not json').status;
    assert.equal(status('POST', '/other', HEADERS), 404);
    assert.equal(status('POST', '/toString', HEADERS), 404);
    assert.equal(status('GET', '/names', HEADERS), 405);
    assert.equal(status('POST', '/names', { Origin: 'https://evil.example' }), 403);
    assert.equal(status('POST', '/names', { origin: HEADERS.origin, 'content-type': 'text/plain' }), 415);
    assert.equal(status('POST', '/names', HEADERS), 400);
  });

  await test('the server listens on loopback alone', () => {
    load();
    const { Interface, Port, start } = world.servers[0];
    assert.deepEqual([Interface, Port, start], ['127.0.0.1', 47891, true]);
  });

  finish();
}

void main();
