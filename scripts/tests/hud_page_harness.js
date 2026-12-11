// What the tests of home/.hammerspoon/hud.js share (hud_page_test.js,
// hud_page_icons_test.js): the page on a fake DOM, a payload to render, and
// the runner. A test file ends with finish().
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repo = process.argv[2];
const logPath = process.argv[3];
assert(repo, 'pass the repo path');
assert(logPath, 'pass the event log path');

const { clockText, filterRows, initHud } = require(path.join(repo, 'home/.hammerspoon/hud.js'));
const { FakeElement } = require('./hud_page_doubles.js');

let scenario = 'setup';
function note(msg) {
  const line = `${new Date().toISOString().replace(/\.\d{3}Z$/, 'Z')} [${scenario}] ${msg}\n`;
  fs.appendFileSync(logPath, line);
  process.stdout.write(line);
}

function makeEnv() {
  const ids = Object.fromEntries(
    [
      'shell',
      'rail',
      'pane',
      'pane-title',
      'pane-search',
      'pane-hint',
      'pane-body',
      'pane-footer',
      'clock-date',
      'clock-time',
    ].map((id) => [id, new FakeElement()]),
  );
  const doc = Object.assign(new FakeElement(), {
    documentElement: new FakeElement(),
    getElementById: (id) => ids[id],
    createElement: () => new FakeElement(),
  });
  const messages = [];
  const rafQueue = [];
  // The page's clock: `now` is the time it reads, `timers` what it has
  // pending ({ fn, ms }, each its own id).
  const clock = { now: new Date(2026, 11, 10, 14, 32, 40, 250), timers: new Set() };
  const win = {
    webkit: { messageHandlers: { hud: { postMessage: (m) => messages.push(m) } } },
    requestAnimationFrame: (cb) => rafQueue.push(cb),
    Date: class extends Date {
      constructor() {
        super(clock.now);
      }
    },
    setTimeout: (fn, ms) => {
      const timer = { fn, ms };
      clock.timers.add(timer);
      return timer;
    },
    clearTimeout: (timer) => clock.timers.delete(timer),
  };
  const hud = initHud(doc, win);
  return { hud, doc, ids, messages, rafQueue, clock };
}

function samplePayload(extra = {}) {
  return {
    colors: { fg: '#fff', mark: '#fc0' },
    sizes: { row: 48 },
    rail: [
      { id: 'app_windows', pane: 'app_windows', key: 'w', title: 'App windows', sub: 'Ghostty' },
      { id: 'all_windows', pane: 'all_windows', key: 'a', title: 'All Windows' },
      { id: 'eye_breaks', pane: 'eye_breaks', key: 'b', title: 'Eye Break' },
      { id: 'mic_mute', actionId: 'mic_mute', key: 'm', title: 'Microphone' },
      { id: 'shortcuts', pane: 'shortcuts', key: '/', title: 'Shortcuts' },
    ],
    panes: {
      app_windows: {
        kind: 'list',
        title: 'Ghostty Windows',
        hint: '2 windows',
        empty: 'No windows for Ghostty',
        selected: 1,
        rows: [
          {
            id: '101',
            title: '[vm/api]',
            detail: '',
            tags: [{ text: 'mbp' }],
            app: 'Ghostty',
          },
          { id: '102', title: '~/.dotfiles', detail: '', app: 'Ghostty' },
        ],
      },
      all_windows: {
        kind: 'list',
        title: 'All Windows',
        hint: '4 recent',
        empty: 'No windows listed by windowd',
        selected: 1,
        rows: [
          {
            id: '101',
            title: '[vm/api]',
            detail: '',
            tags: [{ text: 'mbp' }],
            app: 'Ghostty',
          },
          {
            id: '201',
            title: 'Meet - standup',
            detail: '',
            tags: [{ text: 'gsuite' }, { text: 'beta' }],
            emblem: { text: 'work', color: '#0b57d0', ink: '#ffffff' },
            app: 'Google Chrome',
          },
          { id: '102', title: '~/.dotfiles', detail: 'minimized', tags: [{ text: 'mbp' }], app: 'Ghostty' },
          { id: '301', title: 'general', detail: '', app: 'Slack' },
        ],
      },
      eye_breaks: {
        kind: 'list',
        title: 'Eye Break',
        hint: '12m',
        footer: 'Last idle: 7m (12:05-12:12)',
        selected: 0,
        rows: [
          { id: 'short', title: 'Take a Short Break Now', detail: '30s · due in 12m' },
          { id: 'snooze', title: 'Snooze 10m', detail: '', disabled: true },
          { id: 'long', title: 'Take a Long Break Now', detail: '10m · due in 50m' },
        ],
      },
      shortcuts: {
        kind: 'shortcuts',
        title: 'Hammerspoon Shortcuts',
        hint: '1 active',
        groups: [{ name: 'HUD', items: [{ keys: 'S', desc: 'Search active pane' }] }],
      },
    },
    activePane: 'all_windows',
    ...extra,
  };
}

// Indexes of the highlighted rail tiles.
function lit(ids) {
  return ids.rail.querySelectorAll('.tile').flatMap((t, i) => (t.classList.contains('active') ? [i] : []));
}

let failures = 0;
function test(name, fn) {
  scenario = name;
  try {
    fn();
    note('PASS');
  } catch (err) {
    failures += 1;
    note(`FAIL: ${err.stack || err}`);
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

module.exports = { repo, clockText, filterRows, makeEnv, samplePayload, lit, test, finish };
