// The runner the node tests share: each scenario's result to the event log
// and stdout, and the exit code. Run as `node <test file> <repo> <event log>`;
// a test file ends with finish().
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const repo = process.argv[2];
const logPath = process.argv[3];
assert(repo, 'pass the repo path');
assert(logPath, 'pass the event log path');

let failures = 0;
let queue = Promise.resolve();
let running = 'setup';
let finished = false;

function note(scenario, msg) {
  const line = `${new Date().toISOString().replace(/\.\d{3}Z$/, 'Z')} [${scenario}] ${msg}\n`;
  fs.appendFileSync(logPath, line);
  process.stdout.write(line);
}

// A promise that never settles leaves node nothing to wait for, so it exits as if all was
// well. 1 is an error node has printed.
process.on('exit', (code) => {
  if (finished || code === 1) return;
  note(running, 'FAIL: node ran out of work before finish(): a test that never ends, or no finish()');
  process.exitCode = 1;
});

// Each test starts once the one before has ended, awaited or not. The promise given back
// is for a caller with something of its own to do after.
function test(name, fn) {
  queue = queue.then(async () => {
    running = name;
    try {
      await fn();
      note(name, 'PASS');
    } catch (err) {
      failures += 1;
      note(name, `FAIL: ${err.stack || err}`);
    }
  });
  return queue;
}

function finish() {
  queue.then(() => {
    finished = true;
    if (failures > 0) {
      note('summary', `FAILED: ${failures} scenario(s)`);
      process.exit(1);
    }
    note('summary', 'ALL PASSED');
  });
}

const loadModule = (...parts) => import(pathToFileURL(path.join(repo, ...parts)).href);

module.exports = { repo, test, finish, loadModule };
