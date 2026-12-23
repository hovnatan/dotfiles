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

let scenario = 'setup';
let failures = 0;

function note(msg) {
  const line = `${new Date().toISOString().replace(/\.\d{3}Z$/, 'Z')} [${scenario}] ${msg}\n`;
  fs.appendFileSync(logPath, line);
  process.stdout.write(line);
}

// An async fn gives a promise back: await it before the next test.
function test(name, fn) {
  scenario = name;
  const pass = () => note('PASS');
  const fail = (err) => {
    failures += 1;
    note(`FAIL: ${err.stack || err}`);
  };
  try {
    const result = fn();
    if (result instanceof Promise) {
      return result.then(pass, fail);
    }
    pass();
  } catch (err) {
    fail(err);
  }
}

function finish() {
  scenario = 'summary';
  if (failures > 0) {
    note(`FAILED: ${failures} scenario(s)`);
    process.exit(1);
  }
  note('ALL PASSED');
}

const loadHudModule = (file) => import(pathToFileURL(path.join(repo, 'chrome_extensions/hud', file)).href);

module.exports = { repo, test, finish, loadHudModule };
