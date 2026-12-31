// What the tests of home/.config/Hammerspoon2/hud_page.js share (hud_page_test.js,
// hud_page_icons_test.js, hud_page_shortcuts_test.js): the page on a fake DOM, a payload
// to render, and the runner (node_runner.js). A test file ends with finish().
const path = require('node:path');
const { repo, test, finish } = require('./node_runner.js');

const config = path.join(repo, 'home/.config/Hammerspoon2');
const { clockParts } = require(path.join(config, 'clock_text.js'));
const { filterRows, initHud } = require(path.join(config, 'hud_page.js'));
const { FakeElement } = require('./hud_page_doubles.js');

function makeEnv() {
  const ids = Object.fromEntries(
    ['shell', 'rail', 'pane', 'pane-search', 'pane-count', 'pane-body', 'pane-footer', 'clock-date', 'clock-time'].map(
      (id) => [id, new FakeElement()],
    ),
  );
  const doc = Object.assign(new FakeElement(), {
    documentElement: new FakeElement(),
    getElementById: (id) => ids[id],
    createElement: () => new FakeElement(),
  });
  const messages = [];
  const clock = { now: new Date(2026, 11, 10, 14, 32, 40, 250), timers: new Set() };
  const win = {
    clockParts,
    webkit: { messageHandlers: { hud: { postMessage: (m) => messages.push(m) } } },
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
  return { hud, doc, ids, messages, clock };
}

const PAST_HOVER_MOVE_PX = 10;
function armHover(doc) {
  doc.dispatch('mousemove', { clientX: 0, clientY: 0 });
  doc.dispatch('mousemove', { clientX: PAST_HOVER_MOVE_PX, clientY: 0 });
}

function samplePayload(extra = {}) {
  return {
    colors: { fg: '#fff', mark: '#fc0' },
    sizes: { row: 48 },
    rail: [
      { id: 'app_windows', pane: 'app_windows', key: 'w', title: 'App windows', sub: 'Ghostty' },
      { id: 'all_windows', pane: 'all_windows', key: 'a', title: 'All Windows' },
      { id: 'eye_breaks', pane: 'eye_breaks', key: 'b', title: 'Eye Break', groupStart: true },
      { id: 'mic_mute', actionId: 'mic_mute', key: 'm', title: 'Microphone' },
      { id: 'shortcuts', pane: 'shortcuts', key: '/', title: 'Shortcuts' },
    ],
    panes: {
      app_windows: {
        kind: 'list',
        searchTitle: 'Ghostty Windows',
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
        searchTitle: 'All Windows',
        empty: 'No windows',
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
        searchTitle: 'Eye Break',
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
        searchTitle: 'Shortcuts',
        opensInSearch: true,
        rows: [
          { group: 'Global', keys: '⌥M', desc: 'Mic mute', names: 'alt option', disabled: true },
          { group: 'HUD', keys: 'S', desc: 'Search active pane', names: '', disabled: true },
          { group: 'Global', keys: '⌘←', desc: 'Window to the left half', names: 'cmd command', disabled: true },
        ],
      },
    },
    activePane: 'all_windows',
    ...extra,
  };
}

function lit(ids) {
  return ids.rail.querySelectorAll('.tile').flatMap((t, i) => (t.classList.contains('active') ? [i] : []));
}

module.exports = { repo, clockParts, filterRows, makeEnv, armHover, samplePayload, lit, test, finish };
