// What prompt-grammar does with a prompt, case by case. Nothing sits beneath
// the mod in a test: engine() stands for the model, the event log, the files,
// Rex and the clock the check waits on.

import type { TestBody } from 'claude-code/testing';
import { expect, mock, test } from 'claude-code/testing';

type Engine = {
  answer?: string;
  outputTokens?: number;
  modelFails?: true;
  modelRefused?: true;
  outsideRex?: true;
  rexFails?: true;
  shared?: true;
  copyFails?: true;
};

const USAGE = { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 };
const RAN = { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false };
const TWO_SLIPS = JSON.stringify([
  {
    wrong: 'would it better',
    fixed: 'would it be better',
    why: 'missing "be"',
    explain: 'An adjective such as "better" needs the verb "be" in front of it.',
    examples: ['Would it be faster to rebase?', 'It would be easier to start over.'],
  },
  {
    wrong: 'with fix',
    fixed: 'with the fix',
    why: 'missing article',
    explain: 'A single countable thing that both of us know takes "the".',
    examples: ['Push the branch.', 'Open the file.'],
  },
]);
const PROMPT = 'would it better to push the branch with fix?';
const SLIPS_SHOWN =
  '"would it better" -> "would it be better" (missing "be"); "with fix" -> "with the fix" (missing article)';

const FILE = '/data/4f1c9a2e-0000.md';
const SHARED = '/home/me/hov-shared';

const engine = (on: Parameters<TestBody>[1], how: Engine = {}) => {
  const asked: { model: string; system: string; prompt: string }[] = [];
  const toasts: string[] = [];
  const logged: string[] = [];
  const files: Record<string, string> = {};
  const registered: { name: string; immediate?: true }[] = [];
  const splits: string[][] = [];
  const blocks: string[] = [];
  const copies: string[][] = [];
  const clock = mock.clock(on, { now: 1_000_000 });
  const session = { id: '4f1c9a2e-0000' };

  on('session.id', () => ({ value: session.id }));
  on('session.cwd', () => ({ value: '/work/backend' }));
  on('session.start', (_, e) => ({ cwd: e.cwd }));
  on('command.register', (_, e) => {
    registered.push({ name: e.name, immediate: e.immediate });

    return { value: { command: 'grammar' } };
  });
  on('prompt.submit', (_, e) => ({ text: e.text }));
  on('session.end', (_, e) => ({ sessionId: e.sessionId }));
  on('process.hookEnv', () => ({ value: { CLAUDE_PLUGIN_DATA: '/data' } }));
  mock.env(on, { HOME: '/home/me', ...(how.outsideRex ? {} : { REX_BLOCK: 'block:claude' }) });
  on('fs.exists', (_, e) => ({ value: e.path === SHARED && how.shared === true }));

  on('process.run', (_, e) => {
    const script = e.argv[0] ?? '';
    if (script === 'tee' && e.argv[1] === '-a') {
      const file = e.argv[2] ?? '';
      files[file] = (files[file] ?? '') + (e.init?.stdin ?? '');

      return { value: RAN };
    }
    if (script === 'rex' && how.rexFails) return { value: { ...RAN, exitCode: 1, stderr: 'no server\n' } };
    if (script === 'rex' && e.argv[1] === 'split') {
      splits.push([...e.argv]);
      const block = `block:${splits.length}`;
      blocks.push(block);

      return { value: { ...RAN, stdout: JSON.stringify({ block_ids: [block] }) } };
    }
    if (script === 'rex' && e.argv[1] === 'block' && (e.argv[2] === 'close' || e.argv[2] === 'inspect')) {
      const at = blocks.indexOf(e.argv[3] ?? '');
      if (at === -1) return { value: { ...RAN, exitCode: 3, stderr: 'not found' } };
      if (e.argv[2] === 'close') blocks.splice(at, 1);

      return { value: RAN };
    }
    if (script.endsWith('/../../../../scripts/machine_name.sh')) return { value: { ...RAN, stdout: 'mbp\n' } };
    if (script === 'rsync') {
      copies.push([...e.argv]);

      return { value: how.copyFails ? { ...RAN, exitCode: 23, stderr: 'disk full\n' } : RAN };
    }
    if (!script.endsWith('/../../../../scripts/event_log_note.sh') || e.argv[1] !== 'claude_prompt_grammar') {
      throw new Error(`a process the mod should not run: ${e.argv.join(' ')}`);
    }
    logged.push(e.argv.slice(2).join(' '));

    return { value: RAN };
  });
  on('model.complete', (_, e) => {
    asked.push({ model: e.model, system: e.system ?? '', prompt: e.prompt });

    if (how.modelRefused) return { deny: 'the model opus is not allowed here' };
    const usage = { ...USAGE, output_tokens: how.outputTokens ?? 0 };

    return how.modelFails
      ? { value: { isAnswered: false, reason: 'empty-reply', usage } }
      : { value: { isAnswered: true, text: how.answer ?? '[]', usage } };
  });
  on('ui.toast', (_, e) => {
    toasts.push(e.text);

    return { value: undefined };
  });
  return { asked, toasts, logged, files, registered, splits, blocks, copies, clock, session };
};

type Kind = 'composer' | 'bridge' | 'sdk' | 'task-notification';

const submit = ($: Parameters<TestBody>[0], text: string, kind: Kind = 'composer') =>
  $.prompt.submit({ text, wait: false, origin: { kind } });

// typed($, clock, "..."): the prompt entered, then the moment after it, when
// the check the mod left on a timer has run.
const typed = async (
  $: Parameters<TestBody>[0],
  clock: ReturnType<typeof mock.clock>,
  text: string,
  kind: Kind = 'composer',
) => {
  const entered = await submit($, text, kind);
  await clock.advance(1);

  return entered;
};

const grammar = ($: Parameters<TestBody>[0]) =>
  $.command.run({
    command: 'grammar',
    args: '',
    origin: { kind: 'composer' },
    presentation: { isFullscreen: false, columns: 80 },
  });

test('slips are logged, and explained in the file of the session', async ($, on) => {
  const { asked, logged, files, clock } = engine(on, { answer: TWO_SLIPS });

  expect(await typed($, clock, PROMPT)).toEqual({ text: PROMPT });

  expect(asked).toHaveLength(1);
  expect(asked[0]?.model).toBe('opus');
  expect(asked[0]?.prompt).toBe(`<message>\n${PROMPT}\n</message>`);
  expect(asked[0]?.system).toContain('JSON array');
  expect(logged).toEqual([`backend 4f1c9a2e 2 slips: ${SLIPS_SHOWN}`]);

  expect(Object.keys(files)).toEqual([FILE]);
  expect(files[FILE]).toMatch(/^# \d{4}-\d\d-\d\d \d\d:\d\d would it better to push the branch with fix\?\n\n/);
  expect(files[FILE]).toContain(`## would it better -> would it be better

An adjective such as "better" needs the verb "be" in front of it.

- Would it be faster to rebase?
- It would be easier to start over.

## with fix -> with the fix
`);
});

test('the prompt enters before its check is asked for', async ($, on) => {
  const { asked, clock } = engine(on, { answer: TWO_SLIPS });

  await submit($, PROMPT);
  expect(asked).toHaveLength(0);

  await clock.advance(1);
  expect(asked).toHaveLength(1);
});

test('a clean prompt is logged and left out of the file', async ($, on) => {
  const { logged, files, splits, clock } = engine(on);

  await typed($, clock, 'can you run the tests again?');

  expect(logged).toEqual(['backend 4f1c9a2e clean']);
  expect(files).toEqual({});
  expect(splits).toEqual([]);
});

test('a later prompt goes after the ones before it', async ($, on) => {
  const { files, clock } = engine(on, { answer: TWO_SLIPS });

  await typed($, clock, 'can you run the tests again?');
  await typed($, clock, 'and what is the status now?');

  const written = files[FILE] ?? '';
  expect(written).toContain('can you run the tests again?');
  expect(written.indexOf('and what is the status now?')).toBeGreaterThan(
    written.indexOf('can you run the tests again?'),
  );
});

test('slips are copied to the shared folder, under the name of the machine', async ($, on) => {
  const { files, copies, clock } = engine(on, { answer: TWO_SLIPS, shared: true });

  await typed($, clock, PROMPT);

  expect(files[FILE]).toContain('## with fix -> with the fix');
  expect(copies).toHaveLength(1);
  expect(copies[0]?.slice(-2)).toEqual(['/data/', `${SHARED}/grammar/mbp/`]);
});

test('nothing is copied on a machine without the shared folder, and nothing said', async ($, on) => {
  const { copies, toasts, clock } = engine(on, { answer: TWO_SLIPS });

  await typed($, clock, PROMPT);

  expect(copies).toEqual([]);
  expect(toasts).toEqual([]);
});

test('a clean prompt copies nothing', async ($, on) => {
  const { copies, clock } = engine(on, { shared: true });

  await typed($, clock, PROMPT);

  expect(copies).toEqual([]);
});

test('a copy that fails is said on screen, and the slips stay in the file', async ($, on) => {
  const { files, toasts, clock } = engine(on, { answer: TWO_SLIPS, shared: true, copyFails: true });

  await typed($, clock, PROMPT);

  expect(files[FILE]).toContain('## with fix -> with the fix');
  expect(toasts.at(-1)).toBe('slips not shared: rsync exited with 23: disk full');
});

test('what I did not type, or is too short, is not checked', async ($, on) => {
  const { asked, clock } = engine(on, { answer: TWO_SLIPS });

  await typed($, clock, PROMPT, 'sdk');
  await typed($, clock, PROMPT, 'task-notification');
  await typed($, clock, 'commit and push');
  await $.prompt.submit({
    text: '/review would it better to merge?',
    wait: false,
    origin: { kind: 'composer' },
    command: { name: 'review', args: 'would it better to merge?' },
  });
  await clock.advance(1);

  expect(asked).toHaveLength(0);
});

test('a prompt sent over Remote Control is checked', async ($, on) => {
  const { asked, clock } = engine(on);

  await typed($, clock, PROMPT, 'bridge');

  expect(asked).toHaveLength(1);
});

test('no answer from the model is a failed check, said on screen and in the log', async ($, on) => {
  const { logged, toasts, clock } = engine(on, { modelFails: true });

  await typed($, clock, PROMPT);

  expect(logged).toEqual(['backend 4f1c9a2e FAILED, no answer from the model (empty-reply)']);
  expect(toasts).toEqual(['prompt not checked: no answer from the model (empty-reply)']);
});

test('an answer that is not the list asked for fails the check, and is not read as clean', async ($, on) => {
  const { logged, clock } = engine(on, { answer: '{"wrong":"with fix"}' });

  await typed($, clock, PROMPT);

  expect(logged).toEqual([
    `backend 4f1c9a2e unread answer: ${JSON.stringify('{"wrong":"with fix"}')}`,
    'backend 4f1c9a2e FAILED, the model\'s answer is not a list: {"wrong":"with fix"}',
  ]);
});

test('a call the engine refuses is a failed check, on screen and in the log', async ($, on) => {
  const { logged, toasts, clock } = engine(on, { modelRefused: true });

  await typed($, clock, PROMPT);

  const why = 'prompt-grammar: $.model.complete: the model opus is not allowed here';
  expect(logged).toEqual([`backend 4f1c9a2e FAILED, ${why}`]);
  expect(toasts).toEqual([`prompt not checked: ${why}`]);
});

test('an answer cut at the token cap says so', async ($, on) => {
  const { logged, clock } = engine(on, { answer: '[{"wrong":"with fix","fixed":"with the', outputTokens: 4000 });

  await typed($, clock, PROMPT);

  expect(logged.at(-1)).toBe("backend 4f1c9a2e FAILED, the model's answer was cut at 4000 tokens");
});

test('a slip without its explanation fails the check', async ($, on) => {
  const { logged, clock } = engine(on, {
    answer: '[{"wrong":"with fix","fixed":"with the fix","why":"missing article"}]',
  });

  await typed($, clock, PROMPT);

  expect(logged.at(-1)).toContain(
    "FAILED, an entry of the model's answer is not { wrong, fixed, why, explain, examples }",
  );
});

test('a list taken back and written again fails the check, and the log keeps the answer', async ($, on) => {
  const answer = `${TWO_SLIPS}\n\nWait, the second is no slip.\n\n[]`;
  const { logged, toasts, clock } = engine(on, { answer });

  await typed($, clock, PROMPT);

  expect(toasts).toHaveLength(1);
  expect(toasts[0]).toContain("prompt not checked: the model's answer is not JSON (");
  expect(logged).toHaveLength(2);
  expect(logged[0]).toBe(`backend 4f1c9a2e unread answer: ${JSON.stringify(answer)}`);
  expect(logged[1]).toContain("FAILED, the model's answer is not JSON (");
});

test('/grammar opens the file in a Rex pane, and closes the pane when it is open', async ($, on) => {
  const { files, splits, blocks } = engine(on);

  expect(await grammar($)).toEqual({ text: 'Grammar pane opened.', isTextDisplayOnly: true });
  expect(files).toEqual({ [FILE]: '' });
  expect(splits).toHaveLength(1);
  expect(splits[0]?.join(' ')).toContain('rex split -b block:claude --split=right');
  expect(splits[0]).toContain('--focus=true');
  expect(splits[0]?.at(-1)).toBe(FILE);

  expect(await grammar($)).toEqual({ text: 'Grammar pane closed.', isTextDisplayOnly: true });
  expect(blocks).toEqual([]);
});

test('slips open the pane on their file, the focus left where I type', async ($, on) => {
  const { splits, clock } = engine(on, { answer: TWO_SLIPS });

  await typed($, clock, PROMPT);

  expect(splits).toHaveLength(1);
  expect(splits[0]?.join(' ')).toContain('rex split -b block:claude --split=right');
  expect(splits[0]).toContain('--focus=false');
  expect(splits[0]?.at(-1)).toBe(FILE);
  expect((await grammar($)).text).toBe('Grammar pane closed.');
});

test('slips leave an open pane as it is, whichever opened it', async ($, on) => {
  const { splits, toasts, clock } = engine(on, { answer: TWO_SLIPS });

  await grammar($);
  await typed($, clock, PROMPT);
  await typed($, clock, PROMPT);

  expect(splits).toHaveLength(1);
  expect(toasts).toEqual([]);
});

test('two checks that end together open one pane', async ($, on) => {
  const { splits, clock } = engine(on, { answer: TWO_SLIPS });

  await submit($, PROMPT);
  await submit($, PROMPT);
  await clock.advance(1);

  expect(splits).toHaveLength(1);
});

test('slips open the pane again after I closed it', async ($, on) => {
  const { blocks, clock } = engine(on, { answer: TWO_SLIPS });

  await typed($, clock, PROMPT);
  await grammar($);
  await typed($, clock, PROMPT);
  expect(blocks).toEqual(['block:2']);

  blocks.length = 0;
  await typed($, clock, PROMPT);
  expect(blocks).toEqual(['block:3']);
});

test('slips of a session I have cleared are a toast, and open no pane', async ($, on) => {
  const { files, splits, toasts, session, clock } = engine(on, { answer: TWO_SLIPS });

  await submit($, PROMPT);
  session.id = '9b2d7c10-0000';
  await clock.advance(1);

  expect(Object.keys(files)).toEqual([FILE]);
  expect(splits).toEqual([]);
  expect(toasts).toEqual([SLIPS_SHOWN]);
});

test('outside Rex slips are a toast', async ($, on) => {
  const { splits, toasts, clock } = engine(on, { answer: TWO_SLIPS, outsideRex: true });

  await typed($, clock, PROMPT);

  expect(splits).toEqual([]);
  expect(toasts).toEqual([SLIPS_SHOWN]);
});

test('a Rex that fails is said on screen and logged, and the slips are still shared', async ($, on) => {
  const { files, toasts, logged, copies, clock } = engine(on, { answer: TWO_SLIPS, rexFails: true, shared: true });

  await typed($, clock, PROMPT);

  expect(toasts).toEqual(['grammar pane not opened: rex exited with 1: no server', SLIPS_SHOWN]);
  expect(logged.at(-1)).toBe('backend 4f1c9a2e PANE NOT OPENED, rex exited with 1: no server');
  expect(files[FILE]).toContain('## with fix -> with the fix');
  expect(copies).toHaveLength(1);
});

test('/grammar runs at once while Claude works, not from the queue', async ($, on) => {
  const { registered } = engine(on);

  await $.session.start({ cwd: '/work/backend', surface: 'terminal', isInteractive: true });

  expect(registered).toEqual([{ name: 'grammar', immediate: true }]);
});

test('/grammar opens a new pane after I quit nvim in the last one', async ($, on) => {
  const { blocks } = engine(on);

  await grammar($);
  blocks.length = 0;

  expect((await grammar($)).text).toBe('Grammar pane opened.');
  expect(blocks).toEqual(['block:2']);
});

test('the pane closes with the session', async ($, on) => {
  const { blocks } = engine(on);

  await grammar($);
  await $.session.end({ reason: 'clear', sessionId: '4f1c9a2e-0000', resume: { id: '4f1c9a2e-0000' } });

  expect(blocks).toEqual([]);
});

test('outside Rex /grammar names the file', async ($, on) => {
  const { splits } = engine(on, { outsideRex: true });

  expect((await grammar($)).text).toContain(FILE);
  expect(splits).toEqual([]);
});

test('a Rex that fails is said in the answer of /grammar', async ($, on) => {
  engine(on, { rexFails: true });

  expect((await grammar($)).text).toBe('Grammar pane: rex exited with 1: no server');
});

test('a long prompt, most of it a paste, is sent as its two ends', async ($, on) => {
  const { asked, clock } = engine(on);
  const long = `why does this fail? ${'x'.repeat(5000)} is it the limit?`;

  await typed($, clock, long);

  const sent = asked[0]?.prompt ?? '';
  expect(sent).toContain('why does this fail?');
  expect(sent).toContain('\n[...]\n');
  expect(sent).toContain('is it the limit?');
  expect(sent.length).toBeLessThan(2100);
});
