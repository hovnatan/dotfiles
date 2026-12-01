// What the mod decides at each end of a turn, case by case (the diagram at the
// top of register.ts). Nothing sits beneath the mod in a test: engine()
// (test-engine.ts) stands for the machine. The push's wait is push.test.ts's.

import { expect, test } from 'claude-code/testing';
import {
  ARMED,
  BARE,
  BUILD,
  DONE,
  ends,
  engine,
  HELD,
  held,
  MONITOR,
  notDone,
  OUTSIDE,
  over,
  prompts,
  pushed,
  QUIET,
  quiet,
  SERVED,
  SESSION,
  SHELL,
  stop,
  WAKEUP,
  WAKING,
  WHO,
} from './test-engine';

// --- the rule: when a session is waiting for the person -----------------------

test('a turn that ended with nothing left is done', async ($, on) => {
  const { log, toasts, ran } = engine(on, BARE);

  await ends($);

  expect(toasts).toEqual([]);
  // Outside tmux nothing but the log is run: tmux is asked nothing.
  expect(ran).toEqual([
    `event_log_note.sh claude_session_done ${WHO} ${DONE}`,
    `event_log_note.sh claude_session_done ${WHO} ${OUTSIDE}`,
  ]);
  expect(log).toEqual([DONE, OUTSIDE]);
});

// The monitor's next event starts a turn: the session is working, however
// long it takes.
test('a turn that ended with a monitor or a shell still running is not done', async ($, on) => {
  const { log, ran, clock } = engine(on);

  await ends($, [SHELL, MONITOR]);
  await clock.advance(600_000);

  expect(log).toEqual([notDone('shell, monitor')]);
  // Neither tmux nor Pushover is asked anything.
  expect(ran.length).toBe(1);
});

test('a turn that ended with a wakeup scheduled is not done', async ($, on) => {
  const { log, posts, clock } = engine(on);

  await ends($, [], [WAKEUP]);
  await clock.advance(600_000);

  expect(posts).toEqual([]);
  expect(log).toEqual([WAKING]);
});

test('the last event of a monitor is done: the turn after the task is gone', async ($, on) => {
  const { log } = engine(on, BARE);

  await ends($, [MONITOR]);
  await $.turn.start({ text: '', turnId: 't2' });
  await ends($);

  expect(log).toEqual([notDone('monitor'), DONE, OUTSIDE]);
});

// A session that kept a dev server running was never done (2026-11-20):
// nothing tells a server from a build but whether the person has prompted
// since it started.
test('a shell holds until the person prompts again: from then on it is a server', async ($, on) => {
  const { log } = engine(on, BARE);

  await prompts($);
  await ends($, [SHELL]);
  expect(log).toEqual([HELD]);

  await prompts($);
  await ends($, [SHELL]);

  expect(log).toEqual([HELD, SERVED, OUTSIDE]);
});

test('a prompt over Remote Control is the person too', async ($, on) => {
  const { log } = engine(on, BARE);

  await ends($, [SHELL]);
  await prompts($, 'bridge');
  await ends($, [SHELL]);

  expect(log).toEqual([HELD, SERVED, OUTSIDE]);
});

// Both are prompts to the engine (seen live, 2026-11-20), and neither is the
// person: the build they report on is still the turn's own.
test("a task's notification and a wakeup draw no line: the shell still holds", async ($, on) => {
  const { log } = engine(on, BARE);

  await ends($, [SHELL]);
  await prompts($, 'task-notification');
  await ends($, [SHELL]);
  await prompts($, 'scheduled-trigger');
  await ends($, [SHELL]);

  expect(log).toEqual([HELD, HELD, HELD]);
});

test('a shell started since the prompt holds beside a server', async ($, on) => {
  const { log } = engine(on, BARE);

  await ends($, [SHELL]);
  await prompts($);
  await ends($, [SHELL, BUILD]);
  expect(log).toEqual([HELD, HELD]);

  // The build's exit starts a turn, and the server alone is left.
  await prompts($, 'task-notification');
  await ends($, [SHELL]);

  expect(log).toEqual([HELD, HELD, SERVED, OUTSIDE]);
});

// Only a shell can be a server: a monitor or a wakeup taken for one would
// be done at each of its events.
test('a monitor and a wakeup from before the prompt still hold', async ($, on) => {
  const { log, clock } = engine(on, BARE);

  await ends($, [MONITOR, SHELL], [WAKEUP]);
  await prompts($);
  await ends($, [MONITOR, SHELL]);
  await prompts($);
  await ends($, [SHELL], [WAKEUP]);
  await clock.advance(600_000);

  expect(log).toEqual([notDone('monitor, shell'), notDone('monitor'), WAKING]);
});

// The turn that started the server and then asked something: time is all
// that tells it from a build.
test('shells alone and ten quiet minutes: taken for waiting, and the push after ten more', async ($, on) => {
  const { log, posts, clock } = engine(on);

  await ends($, [SHELL]);
  await clock.advance(599_000);
  expect(log).toEqual([HELD]);

  await clock.advance(1_000);
  expect(log).toEqual([HELD, QUIET, ARMED]);

  await clock.advance(600_000);
  expect(posts).toEqual([pushed('went quiet with background tasks running (shell) 600s ago and is still unwatched')]);
});

// One of two shells exits after the quiet wait: its notification's turn ends
// beside the other, which is a server by now, and not ten more minutes on.
test('the shells of a quiet wait are servers after it: a later end beside one is done at once', async ($, on) => {
  const { log, clock } = engine(on, BARE);

  await ends($, [SHELL, BUILD]);
  await clock.advance(600_000);
  expect(log.length).toBe(3);

  await prompts($, 'task-notification');
  await ends($, [SHELL]);

  expect(log).toEqual([held('shell, shell'), quiet('shell, shell'), OUTSIDE, SERVED, OUTSIDE]);
});

test('a turn that starts ends the quiet wait, and its end starts another', async ($, on) => {
  const { log, clock } = engine(on, BARE);

  await ends($, [SHELL]);
  await clock.advance(400_000);
  await prompts($, 'task-notification');
  await clock.advance(400_000);
  expect(log).toEqual([HELD]);

  await ends($, [SHELL]);
  await clock.advance(599_000);
  expect(log).toEqual([HELD, HELD]);
  await clock.advance(1_000);

  expect(log).toEqual([HELD, HELD, QUIET, OUTSIDE]);
});

test('the quiet wait is as long as CLAUDE_SESSION_QUIET_SECONDS says', async ($, on) => {
  const { log, clock } = engine(on, { env: { TMUX: '', CLAUDE_SESSION_QUIET_SECONDS: '30' } });

  await ends($, [SHELL]);
  await clock.advance(30_000);

  expect(log).toEqual([held('shell', 30), quiet('shell', 30), OUTSIDE]);
});

test('a CLAUDE_SESSION_QUIET_SECONDS that is no number is a failure said aloud', async ($, on) => {
  const { log, toasts, clock } = engine(on, { env: { TMUX: '', CLAUDE_SESSION_QUIET_SECONDS: '10m' } });

  await ends($, [SHELL]);
  await clock.advance(600_000);

  const what =
    'CLAUDE_SESSION_QUIET_SECONDS is "10m", not a whole number of seconds above 0; background tasks running (shell): no push';
  expect(log).toEqual([`stop: FAILED, ${what}`]);
  expect(toasts).toEqual([`session-done: ${what}`]);
});

// A Stop hook that blocks (a /goal, a plugin's) sends the same turn on, with
// no turn.start, and the Stop fires again when it is over.
test('a Stop is not the end: a blocked one decides nothing, and the last one is what counts', async ($, on) => {
  const { log, ran } = engine(on);

  await stop($);
  expect(ran).toEqual([]);

  await ends($, [SHELL]);

  expect(log).toEqual([HELD]);
});

test("a subagent's end decides nothing, and leaves what the main loop's Stop said", async ($, on) => {
  const { log, ran } = engine(on, BARE);

  await over($, 'answer', 'a1');
  await over($, 'error', 'a1');
  expect(ran).toEqual([]);

  await stop($, [MONITOR]);
  await over($, 'answer', 'a1');
  await over($);

  expect(log).toEqual([notDone('monitor')]);
});

test('a turn the model refused is waiting', async ($, on) => {
  const { log } = engine(on, BARE);

  await $.turn.complete({
    answer: '',
    durationMs: 900,
    isAborted: false,
    turnId: 't1',
    reason: 'refusal',
    refusal: { category: null, explanation: null },
  });

  expect(log).toEqual(['stop: refused', OUTSIDE]);
});

test('an interrupted turn decides nothing', async ($, on) => {
  const { ran } = engine(on);

  await over($, 'aborted');

  expect(ran).toEqual([]);
});

test('an end that cannot be judged is a failure said aloud: no push', async ($, on) => {
  const { log, toasts, posts, clock } = engine(on);

  // No Stop before the end; a Stop without each list in turn; and a reason
  // for the end that a later Claude Code might give.
  await over($);
  await $.classic.Stop({ ...SESSION, stop_hook_active: false, session_crons: [] });
  await over($);
  await $.classic.Stop({ ...SESSION, stop_hook_active: false, background_tasks: [] });
  await over($);
  await over($, 'paused' as 'answer');
  await clock.advance(600_000);

  const so = ', so whether the session is done is unknown: no push';
  expect(log).toEqual([
    `stop: FAILED, the turn ended with no Stop before it${so}`,
    `stop: FAILED, the Stop input has no background_tasks (update Claude Code: 2.1.329 sends it)${so}`,
    `stop: FAILED, the Stop input has no session_crons (update Claude Code: 2.1.329 sends it)${so}`,
    `stop: FAILED, the turn ended for a reason this mod does not know ("paused")${so}`,
  ]);
  expect(toasts[0]).toBe(`session-done: the turn ended with no Stop before it${so}`);
  expect(toasts.length).toBe(4);
  expect(posts).toEqual([]);
});

// A turn interrupted after a blocked Stop never comes to its end, and what
// that Stop left is not the next turn's.
test('what a Stop said is for its own turn: the next end with no Stop is not judged by it', async ($, on) => {
  const { log } = engine(on, BARE);

  await stop($, [MONITOR]);
  await $.turn.start({ text: 'never mind', turnId: 't2' });
  await over($);

  expect(log.length).toBe(1);
  expect(log[0]?.startsWith('stop: FAILED, the turn ended with no Stop before it')).toBe(true);
});

// --- the mark that the mod is running -----------------------------------------

// loaded-check.sh, a SessionStart hook of settings.json, runs beneath the mod
// and reads the mark from claude's environment
// (scripts/tests/session_done_loaded_check_test.sh has its half).
test("a SessionStart carries the mod's mark to the hooks beneath it, and no further", async ($, on) => {
  const seen: string[] = [];
  on('env.set', (_, e) => {
    seen.push(`${e.name}=${e.value ?? '(unset)'}`);

    return { value: {} };
  });
  on('classic.SessionStart', () => {
    seen.push('the hooks beneath');

    return {};
  });

  await $.classic.SessionStart({ source: 'clear', ...SESSION });

  expect(seen).toEqual([
    `SESSION_DONE_MOD_SESSION=${SESSION.session_id}`,
    'the hooks beneath',
    'SESSION_DONE_MOD_SESSION=(unset)',
  ]);
});

test('a mark the engine would not set is a failure said aloud', async ($, on) => {
  const { log, toasts } = engine(on, BARE);
  on('env.set', () => ({ value: { deny: 'held by managed settings' } }));
  on('classic.SessionStart', () => ({}));

  await $.classic.SessionStart({ source: 'startup', ...SESSION });

  const said =
    'the mark loaded-check.sh goes by could not be set (held by managed settings), so it warns of a mod that is running';
  expect(log).toEqual([`session: FAILED, ${said}`]);
  expect(toasts).toEqual([`session-done: ${said}`]);
});
