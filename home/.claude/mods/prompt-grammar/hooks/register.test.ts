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
  uploadTo?: string;
  uploadFails?: true;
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

const FILE = '/data/4f1c9a2e-0000.md';
const UPLOAD_TO = '/home/me/.config/prompt-grammar/upload-to';

const engine = (on: Parameters<TestBody>[1], how: Engine = {}) => {
  const asked: { model: string; system: string; prompt: string }[] = [];
  const toasts: string[] = [];
  const logged: string[] = [];
  const files: Record<string, string> = {};
  const registered: { name: string; immediate?: true }[] = [];
  const splits: string[][] = [];
  const blocks: string[] = [];
  const uploads: string[][] = [];
  const clock = mock.clock(on, { now: 1_000_000 });

  on('session.id', () => ({ value: '4f1c9a2e-0000' }));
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
  on('fs.exists', (_, e) => ({ value: e.path === UPLOAD_TO && how.uploadTo !== undefined }));
  on('fs.read', (_, e) => {
    if (e.path !== UPLOAD_TO) throw new Error(`a file the mod should not read: ${e.path}`);

    return { value: how.uploadTo ?? '' };
  });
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
    if (script === 'rex' && e.argv[1] === 'block' && e.argv[2] === 'close') {
      const at = blocks.indexOf(e.argv[3] ?? '');
      if (at === -1) return { value: { ...RAN, exitCode: 3, stderr: 'not found' } };
      blocks.splice(at, 1);

      return { value: RAN };
    }
    if (script.endsWith('/../../../../scripts/machine_name.sh')) return { value: { ...RAN, stdout: 'mbp\n' } };
    if (script === 'rclone') {
      uploads.push([...e.argv]);

      return { value: how.uploadFails ? { ...RAN, exitCode: 1, stderr: 'no such remote\n' } : RAN };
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
  return { asked, toasts, logged, files, registered, splits, blocks, uploads, clock };
};

type Kind = 'composer' | 'bridge' | 'sdk' | 'task-notification';

// typed($, clock, "..."): the prompt entered, then the moment after it, when
// the check the mod left on a timer has run.
const typed = async (
  $: Parameters<TestBody>[0],
  clock: ReturnType<typeof mock.clock>,
  text: string,
  kind: Kind = 'composer',
) => {
  const entered = await $.prompt.submit({ text, wait: false, origin: { kind } });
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

test('slips are a toast, logged, and explained in the file of the session', async ($, on) => {
  const { asked, logged, files, splits, toasts, clock } = engine(on, { answer: TWO_SLIPS });

  expect(await typed($, clock, PROMPT)).toEqual({ text: PROMPT });

  expect(asked).toHaveLength(1);
  expect(asked[0]?.model).toBe('opus');
  expect(asked[0]?.prompt).toBe(`<message>\n${PROMPT}\n</message>`);
  expect(asked[0]?.system).toContain('JSON array');
  expect(splits).toEqual([]);
  expect(toasts).toEqual([
    '"would it better" -> "would it be better" (missing "be"); "with fix" -> "with the fix" (missing article)',
  ]);
  expect(logged).toEqual([
    'backend 4f1c9a2e 2 slips: "would it better" -> "would it be better" (missing "be"); "with fix" -> "with the fix" (missing article)',
  ]);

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

  await $.prompt.submit({ text: PROMPT, wait: false, origin: { kind: 'composer' } });
  expect(asked).toHaveLength(0);

  await clock.advance(1);
  expect(asked).toHaveLength(1);
});

test('a clean prompt is logged and left out of the file', async ($, on) => {
  const { logged, files, clock } = engine(on);

  await typed($, clock, 'can you run the tests again?');

  expect(logged).toEqual(['backend 4f1c9a2e clean']);
  expect(files).toEqual({});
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

test('slips are uploaded under the name of the machine, where upload-to names a remote', async ($, on) => {
  const { files, uploads, clock } = engine(on, { answer: TWO_SLIPS, uploadTo: 'dropbox:grammar\n' });

  await typed($, clock, PROMPT);

  expect(files[FILE]).toContain('## with fix -> with the fix');
  expect(uploads).toEqual([
    ['rclone', 'copy', '/data', 'dropbox:grammar/mbp', '--include', '*.md', '--min-size', '1B'],
  ]);
});

test('nothing is uploaded without upload-to', async ($, on) => {
  const { uploads, clock } = engine(on, { answer: TWO_SLIPS });

  await typed($, clock, PROMPT);

  expect(uploads).toEqual([]);
});

test('a clean prompt uploads nothing', async ($, on) => {
  const { uploads, clock } = engine(on, { uploadTo: 'dropbox:grammar\n' });

  await typed($, clock, PROMPT);

  expect(uploads).toEqual([]);
});

test('an upload that fails is said on screen and in the log, and the slips stay in the file', async ($, on) => {
  const { files, logged, toasts, clock } = engine(on, {
    answer: TWO_SLIPS,
    uploadTo: 'dropbox:grammar',
    uploadFails: true,
  });

  await typed($, clock, PROMPT);

  expect(files[FILE]).toContain('## with fix -> with the fix');
  expect(toasts.at(-1)).toBe('slips not uploaded: rclone exited with 1: no such remote');
  expect(logged.at(-1)).toBe('backend 4f1c9a2e UPLOAD FAILED, rclone exited with 1: no such remote');
});

test('an upload-to with no remote in it is refused, as rclone would fill a local folder', async ($, on) => {
  const { toasts, uploads, clock } = engine(on, { answer: TWO_SLIPS, uploadTo: 'grammar\n' });

  await typed($, clock, PROMPT);

  expect(uploads).toEqual([]);
  expect(toasts.at(-1)).toBe(`slips not uploaded: ${UPLOAD_TO} holds "grammar", not one line like dropbox:grammar`);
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
  expect(splits[0]).toContain('--focus');
  expect(splits[0]?.at(-1)).toBe(FILE);

  expect(await grammar($)).toEqual({ text: 'Grammar pane closed.', isTextDisplayOnly: true });
  expect(blocks).toEqual([]);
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
