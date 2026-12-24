// Who is looking, in Rex, by Claude Code's word on the focus and the
// person's prompts (watched.ts). The waits are push.test.ts's, run there in tmux.

import { expect, test } from 'claude-code/testing';
import { armed, asked, DONE, ends, engine, prompts, pushed, REX } from './test-engine';

test('the tab left before the turn ended: pushed, with its Rex session', async ($, on) => {
  const { log, posts, ran, clock, setFocus } = engine(on, REX);

  await prompts($);
  setFocus('blurred');
  await clock.advance(41_000);
  await ends($);
  expect(log).toEqual([DONE, armed('blurred, input 41s ago')]);

  await clock.advance(600_000);
  expect(posts).toEqual([pushed('done 600s ago and is still unwatched', 'mbp/backend', 'Rex: Web')]);
  expect(ran).toContain('rex --autostart=false session inspect block:01a2 --json');
  expect(asked(ran)).toEqual([]);
});

test('the tab in front, and a prompt typed there lately: no wait', async ($, on) => {
  const { log, clock, setFocus } = engine(on, REX);

  setFocus('focused');
  await prompts($);
  await clock.advance(1_799_000);
  await ends($);

  expect(log).toEqual([DONE, 'push: none, watched now']);
});

test('back at the tab during the wait: no push', async ($, on) => {
  const { log, posts, clock, setFocus } = engine(on, REX);

  await prompts($);
  setFocus('blurred');
  await ends($);
  await clock.advance(60_000);
  setFocus('focused');
  await clock.advance(600_000);

  expect(log[2]).toBe('wait: seen after 65s, no push');
  expect(posts).toEqual([]);
});

// The terminal reports a focus that changes, not the one there is.
test('claude started in the tab in front, which was not left since: no wait', async ($, on) => {
  const { log } = engine(on, REX);

  await prompts($);
  await ends($);

  expect(log).toEqual([DONE, 'push: none, watched now']);
});

test('a tab nobody has opened, prompted from the phone, is not watched', async ($, on) => {
  const { log } = engine(on, REX);

  await prompts($, 'bridge');
  await ends($);

  expect(log).toEqual([DONE, armed('unknown, no input yet')]);
});

test('a focus with no input for 30 minutes is not believed, nor a prompt from the phone', async ($, on) => {
  const { log, clock, setFocus } = engine(on, REX);

  setFocus('focused');
  await prompts($);
  await clock.advance(1_800_000);
  await prompts($, 'bridge');
  await ends($);

  expect(log).toEqual([DONE, armed('focused, input 1800s ago')]);
});

test('one setting says how long input counts for, in Rex as in tmux', async ($, on) => {
  const { log, clock, setFocus } = engine(on, { env: { ...REX.env, TMUX_WATCHED_STALE_SECONDS: '60' } });

  setFocus('focused');
  await prompts($);
  await clock.advance(60_000);
  await ends($);

  expect(log).toEqual([DONE, armed('focused, input 60s ago')]);
});

test('a session Rex cannot name is a failure in the log, and no push', async ($, on) => {
  const { log, posts, clock } = engine(on, { ...REX, sessionGone: true });

  await ends($);
  await clock.advance(600_000);

  expect(log[2]).toMatch(/^wait: FAILED, rex session inspect: .*; no push$/);
  expect(posts).toEqual([]);
});

test('tmux in Rex is asked as tmux', async ($, on) => {
  const { ran } = engine(on, { env: { REX_BLOCK: 'block:01a2' } });

  await ends($);

  expect(asked(ran)).toEqual(['tmux_watched.sh pane %4']);
});
