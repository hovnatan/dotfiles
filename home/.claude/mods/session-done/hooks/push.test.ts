// What the push's wait does at each tick and at a turn's start, case by case
// (the diagram at the top of push.ts). Nothing sits beneath the mod in a test:
// engine() (test-engine.ts) stands for the machine, tmux_watched.sh's answers
// and Pushover among it. tmux_watched.sh itself is
// scripts/tests/tmux_watched_test.sh's.

import { expect, test } from 'claude-code/testing';
import {
  ARMED,
  AWAY,
  asked,
  BROKEN,
  DONE,
  ends,
  engine,
  GONE,
  HELD,
  HUNG,
  MONITOR,
  NOBODY,
  notDone,
  over,
  prompts,
  pushed,
  SERVED,
  SHELL,
  WATCHED,
  WHO,
} from './test-engine';

// --- the push ------------------------------------------------------------------

test('a session that is done and nobody comes to look at is pushed once the debounce has passed', async ($, on) => {
  const { log, toasts, posts, clock } = engine(on, { looks: [NOBODY, AWAY] });

  await ends($);
  await clock.advance(595_000);
  expect(posts).toEqual([]);
  await clock.advance(5_000);

  expect(posts).toEqual([pushed('done 600s ago and is still unwatched')]);
  expect(log).toEqual([
    DONE,
    ARMED,
    'push: sent via http://pushover.test/1/messages.json as mbp/backend after 600s unwatched (pts/1 not focused, input 41s ago)',
  ]);
  expect(toasts).toEqual([]);

  // The wait is over: nothing more is asked or sent.
  await clock.advance(600_000);
  expect(posts.length).toBe(1);
});

// No socket is passed: tmux_watched.sh's tmux finds the server by $TMUX, which
// it inherits, so $TMUX's layout is read by tmux alone.
test('tmux is asked about the pane claude runs in, and is not told which server', async ($, on) => {
  const { ran, clock } = engine(on);

  await ends($);
  await clock.advance(5_000);

  expect(ran).toEqual([
    `event_log_note.sh claude_session_done ${WHO} ${DONE}`,
    'tmux_watched.sh pane %4',
    `event_log_note.sh claude_session_done ${WHO} ${ARMED}`,
    'tmux_watched.sh pane %4',
  ]);
});

// Such a turn has no Stop (seen live, 2026-11-20), so nothing says what is
// left; whatever is, claude is stuck until the person looks.
test('a turn an API error ended is waiting with no Stop before it, and is pushed as such', async ($, on) => {
  const { log, posts, clock } = engine(on, { env: { CLAUDE_PUSH_DEBOUNCE_SECONDS: '10' } });

  await over($, 'error');
  await clock.advance(10_000);

  expect(log[0]).toBe('stop: ended on an API error');
  expect(posts).toEqual([pushed('ended on an API error 10s ago and is still unwatched')]);
});

test('a prompt cancels the pending push', async ($, on) => {
  const { log, posts, clock } = engine(on);

  await ends($);
  await clock.advance(60_000);
  await $.turn.start({ text: 'and the tests?', turnId: 't2' });
  await clock.advance(600_000);

  expect(log).toEqual([DONE, ARMED, 'prompt: user replied, pending push cancelled']);
  expect(posts).toEqual([]);
});

test("a turn that starts by itself cancels it too, a subagent's does not", async ($, on) => {
  const { log, clock } = engine(on);

  await ends($);
  await $.turn.start({ text: 'look at the logs', turnId: 't2', agentId: 'a1' });
  expect(log.length).toBe(2);
  await $.turn.start({ text: '', turnId: 't3' });
  await clock.advance(600_000);

  expect(log).toEqual([DONE, ARMED, 'turn: started with no prompt, pending push cancelled']);
});

// A server's exit is a prompt too, a task's notification, and the log does
// not put it down to the person.
test("a task's notification cancels it, and is named as what started the turn", async ($, on) => {
  const { log, posts, clock } = engine(on);

  await ends($);
  await prompts($, 'task-notification');
  await clock.advance(600_000);

  expect(log).toEqual([DONE, ARMED, 'turn: a task-notification started one, pending push cancelled']);
  expect(posts).toEqual([]);
});

// Typed over a running turn, a prompt starts none then: the origin kept is
// that of the prompt that does.
test('a prompt typed over a running turn draws the line, and names no turn', async ($, on) => {
  const { log } = engine(on);

  await ends($, [SHELL]);
  await prompts($, 'task-notification');
  await $.prompt.submit({ text: 'and commit it', wait: false, turnId: 't2', origin: { kind: 'composer' } });
  await ends($, [SHELL]);
  await prompts($, 'task-notification');

  expect(log).toEqual([HELD, SERVED, ARMED, 'turn: a task-notification started one, pending push cancelled']);
});

test('with no push pending, a prompt runs nothing', async ($, on) => {
  const { ran } = engine(on);

  await $.turn.start({ text: 'hello', turnId: 't1' });

  expect(ran).toEqual([]);
});

test('watched at the end: no wait', async ($, on) => {
  const { log, ran, clock } = engine(on, { looks: [WATCHED] });

  await ends($);
  await clock.advance(600_000);

  expect(log).toEqual([DONE, 'push: none, watched now']);
  expect(ran.filter((r) => r.startsWith('tmux_watched.sh pane')).length).toBe(1);
});

test('seen during the wait: no push', async ($, on) => {
  const { log, posts, clock } = engine(on, { looks: [NOBODY, AWAY, WATCHED] });

  await ends($);
  await clock.advance(600_000);

  expect(log[2]).toBe('wait: seen after 10s, no push');
  expect(posts).toEqual([]);
});

test('the pane gone during the wait, or at the end: no push', async ($, on) => {
  const { log, posts, clock } = engine(on, { looks: [NOBODY, GONE] });

  await ends($);
  await clock.advance(5_000);
  await ends($);
  await clock.advance(600_000);

  expect(log).toEqual([
    DONE,
    ARMED,
    "wait: session or claude's pane %4 gone, no push",
    DONE,
    "push: none, session or claude's pane %4 gone",
  ]);
  expect(posts).toEqual([]);
});

test('unwatched to the end, and the pane gone when its session is asked for: no push', async ($, on) => {
  const { log, posts, clock } = engine(on, { sessionGone: true });

  await ends($);
  await clock.advance(600_000);

  expect(log[2]).toBe("wait: session or claude's pane %4 gone, no push");
  expect(posts).toEqual([]);
});

test('a session with no name is pushed under its machine and latest automatic title', async ($, on) => {
  const { log, posts, clock } = engine(on, { name: null, titles: ['Fix login', 'Fix login redirect'] });

  await ends($);
  await clock.advance(600_000);

  expect(posts).toEqual([pushed('done 600s ago and is still unwatched', 'mbp/Fix login redirect')]);
  expect(log[2]).toContain(' as mbp/Fix login redirect after 600s unwatched ');
});

test('a transcript that cannot be searched for the title: a failure in the log, and no push', async ($, on) => {
  const { log, posts, clock } = engine(on, { name: null, titles: 'unreadable' });

  await ends($);
  await clock.advance(600_000);

  expect(log[2]).toMatch(/^wait: FAILED, .*the session's title: grep: .*; no push$/);
  expect(posts).toEqual([]);
});

test('a session with no name and no title yet is pushed under its machine and folder', async ($, on) => {
  const { log, posts, clock } = engine(on, { name: null });

  await ends($);
  await clock.advance(600_000);

  expect(posts).toEqual([pushed('done 600s ago and is still unwatched', 'mbp/bench')]);
  expect(log[2]).toContain(' as mbp/bench after 600s unwatched ');
});

test('with session-rename not running there is no name: a failure in the log, and no push', async ($, on) => {
  const { log, posts, clock } = engine(on, { name: 'unheard' });

  await ends($);
  await clock.advance(600_000);

  expect(log[2]).toMatch(/^wait: FAILED, .*the session-rename mod, .* is not running; no push$/);
  expect(posts).toEqual([]);
});

test('tmux failing is said, at the end on screen too, and never read as gone', async ($, on) => {
  const { log, toasts, posts, clock } = engine(on, { looks: [BROKEN, NOBODY, BROKEN] });
  const mismatch = BROKEN[1];

  await ends($);
  expect(log).toEqual([DONE, `push: FAILED, ${mismatch}, so whether the turn was seen is unknown`]);
  expect(toasts).toEqual([`session-done: ${mismatch}, so whether the turn was seen is unknown`]);

  await ends($);
  await clock.advance(600_000);
  expect(log.slice(2)).toEqual([DONE, ARMED, `wait: FAILED, ${mismatch}; no push`]);
  expect(toasts.length).toBe(1);
  expect(posts).toEqual([]);
});

// The stand-in refuses a question to tmux that carries no 3 s limit, so
// every test of the push holds the mod to it.
test('a tmux that does not answer in its 3 s fails the same way, and holds nothing up', async ($, on) => {
  const { log, toasts, posts, clock } = engine(on, { looks: [HUNG, NOBODY, HUNG] });

  await ends($);
  expect(log[1]?.startsWith('push: FAILED, ')).toBe(true);
  expect(log.length).toBe(2);
  expect(toasts.length).toBe(1);

  await ends($);
  await clock.advance(600_000);
  expect(log[4]).toMatch(/^wait: FAILED, .+; no push$/);
  expect(log.length).toBe(5);
  expect(posts).toEqual([]);
});

test('an end takes the push still pending from an earlier one, and decides afresh', async ($, on) => {
  const { log, posts, clock } = engine(on);
  const taken = 'turn: another ended, pending push cancelled';

  await ends($);
  await ends($, [MONITOR]);
  await ends($);
  await ends($);
  await clock.advance(5_000);

  expect(log).toEqual([DONE, ARMED, taken, notDone('monitor'), DONE, ARMED, taken, DONE, ARMED]);

  // One wait is left of the three, and it pushes once.
  await clock.advance(600_000);
  expect(posts.length).toBe(1);
});

test('$TMUX with no $TMUX_PANE: the push fails loudly', async ($, on) => {
  const { log, toasts } = engine(on, { env: { TMUX_PANE: '' } });

  await ends($);

  expect(log[1]?.startsWith('push: FAILED, $TMUX is set but $TMUX_PANE is not, so ')).toBe(true);
  expect(log.length).toBe(2);
  expect(toasts.length).toBe(1);
});

test('with no pushover config: the reason in the log, and tmux is asked nothing', async ($, on) => {
  const { log, ran } = engine(on, { config: false });

  await ends($);

  expect(log).toEqual([DONE, 'push: none, no pushover config']);
  expect(asked(ran)).toEqual([]);
});

test('with only one pushover key file: the push fails loudly', async ($, on) => {
  const { log, toasts, ran } = engine(on, { config: 'no-user' });

  await ends($);

  const what = '/home/u/.config/pushover/user is missing (while /home/u/.config/pushover/token exists)';
  expect(log).toEqual([DONE, `push: FAILED, ${what}`]);
  expect(toasts).toEqual([`session-done: ${what}`]);
  expect(asked(ran)).toEqual([]);
});

test('a push that cannot be sent is logged, and the credentials never are', async ($, on) => {
  const { log, posts, clock } = engine(on, { post: 'unreachable', env: { CLAUDE_PUSH_DEBOUNCE_SECONDS: '10' } });

  await ends($);
  await clock.advance(10_000);

  expect(posts.length).toBe(1);
  expect(log[2]).toMatch(/^push: FAILED, .+ \(http:\/\/pushover\.test\/1\/messages\.json; no client attached\)$/);
  expect(log.join('\n')).not.toContain('testtoken');
  expect(log.join('\n')).not.toContain('testuser');
});

test('a debounce that is not a number of seconds: the push fails loudly', async ($, on) => {
  const { log, toasts, posts, clock } = engine(on, { env: { CLAUDE_PUSH_DEBOUNCE_SECONDS: '10m' } });

  await ends($);
  await clock.advance(600_000);

  const what = 'CLAUDE_PUSH_DEBOUNCE_SECONDS is "10m", not a whole number of seconds above 0';
  expect(log).toEqual([DONE, `push: FAILED, ${what}`]);
  expect(toasts).toEqual([`session-done: ${what}`]);
  expect(posts).toEqual([]);
});

test('a push Pushover refuses is logged with its status', async ($, on) => {
  const { log, clock } = engine(on, { post: 429, env: { CLAUDE_PUSH_DEBOUNCE_SECONDS: '10' } });

  await ends($);
  await clock.advance(10_000);

  expect(log[2]).toBe('push: FAILED, HTTP 429 (http://pushover.test/1/messages.json; no client attached)');
});

test('a 200 response whose status is not 1 is logged as a failure', async ($, on) => {
  const { log, clock } = engine(on, {
    post: { status: 200, text: '{"status":0,"errors":["invalid token testtoken"]}' },
    env: { CLAUDE_PUSH_DEBOUNCE_SECONDS: '10' },
  });

  await ends($);
  await clock.advance(10_000);

  expect(log[2]).toBe(
    'push: FAILED, unexpected response: {"status":0,"errors":["invalid token <token>"]} (http://pushover.test/1/messages.json; no client attached)',
  );
  expect(log.join('\n')).not.toContain('testtoken');
});
