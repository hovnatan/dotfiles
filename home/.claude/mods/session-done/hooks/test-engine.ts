// The engine the mod's tests run it on, and their fixtures: engine() stands
// for the machine's environment, the clock, the event log, tmux_watched.sh's
// and Rex's answers and Pushover, and keeps what the mod asked of each.

import type { TestBody } from 'claude-code/testing';
import { mock } from 'claude-code/testing';

// exited(1, 'no client attached'): what $.process.run answers for a program
// that printed that and left with that status.
const exited = (exitCode: number, stdout = '') => ({
  value: { exitCode, stdout: `${stdout}\n`, stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
});

// The session the tests play: its folder and id, "bench 4f1c9a2e" in the log.
export const SESSION = { cwd: '/home/u/work/bench', session_id: '4f1c9a2e-0000-4000-8000-000000000000' };
export const WHO = 'bench 4f1c9a2e';
const TRANSCRIPT = '/home/u/.claude/projects/bench/4f1c9a2e.jsonl';

// tmux_watched.sh pane's answers: exit status and what it prints.
type Look = [number, string];
export const WATCHED: Look = [0, 'pts/1 focused, input 3s ago'];
export const NOBODY: Look = [1, 'no client attached'];
export const AWAY: Look = [1, 'pts/1 not focused, input 41s ago'];
export const GONE: Look = [2, ''];
export const BROKEN: Look = [3, 'tmux: protocol version mismatch (client 8, server 9)'];
// No answer in the time it is given: the call rejects.
export const HUNG: Look = [-1, ''];

type Focus = 'focused' | 'blurred' | 'unknown';

type Engine = {
  // The answers of `pane`, in the order asked; the last one repeats.
  looks?: Look[];
  env?: Record<string, string>;
  // false: no pushover config; 'no-user' / 'no-token': half-configured.
  config?: false | 'no-user' | 'no-token';
  // The POST's answer: a status, a raw 200 body, or no answer at all (Pushover unreachable).
  post?: 'unreachable' | number | { status: number; text: string };
  // The session's name, as session-rename keeps it: null for none; 'unheard' for
  // no such mod running.
  name?: null | 'unheard';
  // The transcript's ai-title rows, as grep prints them (none unless given);
  // 'unreadable' for a grep that fails.
  titles?: string[] | 'unreadable';
  // The tmux or Rex session is gone when the push asks for it.
  sessionGone?: true;
};

// A claude outside tmux and Rex: the rule alone, and no push to wait for.
export const BARE: Engine = { env: { TMUX: '' } };
// A claude in a Rex pane.
export const REX: Engine = { env: { TMUX: '', REX_BLOCK: 'block:01a2' } };

// engine(on, {...}) -> { log, toasts, posts, ran, clock }: the events handed
// to the event log (less the log's name and "bench 4f1c9a2e", which every
// line must carry), the toasts shown, the POSTs made ("<method> <url> <title> |
// <message>"), every program run (by its last path part and arguments), and
// the clock to move.
export const engine = (on: Parameters<TestBody>[1], how: Engine = {}) => {
  const log: string[] = [];
  const toasts: string[] = [];
  const posts: string[] = [];
  const ran: string[] = [];
  const looks = [...(how.looks ?? [NOBODY])];
  let focus: Focus = 'unknown';

  const clock = mock.clock(on, { now: 1_000_000 });
  mock.env(on, {
    HOME: '/home/u',
    TMUX: '/tmp/tmux-1/default,4242,3',
    TMUX_PANE: '%4',
    CLAUDE_PUSHOVER_URL: 'http://pushover.test/1/messages.json',
    ...how.env,
  });
  const hasUser = how.config !== false && how.config !== 'no-user';
  const hasToken = how.config !== false && how.config !== 'no-token';
  on('fs.exists', (_, e) => {
    if (e.path === '/home/u/.config/pushover/user') return { value: hasUser };
    if (e.path === '/home/u/.config/pushover/token') return { value: hasToken };
    throw new Error(`a file the mod should not check: ${e.path}`);
  });
  on('fs.read', (_, e) => {
    if (e.path === '/home/u/.config/pushover/user') return { value: 'testuser\n' };
    if (e.path === '/home/u/.config/pushover/token') return { value: 'testtoken\n' };
    throw new Error(`a file the mod should not read: ${e.path}`);
  });
  on('process.run', (_, e) => {
    const [program = '', ...args] = e.argv;
    const name = program.slice(program.lastIndexOf('/') + 1);
    ran.push([name, ...args].join(' '));

    switch (name === 'tmux_watched.sh' ? `${name} ${args[0]}` : name) {
      case 'tmux_watched.sh pane': {
        if (e.init?.timeoutMs !== 3000) throw new Error('tmux asked with no 3 s limit');
        const look = (looks.length > 1 ? looks.shift() : looks[0]) as Look;
        if (look === HUNG) throw new Error('tmux_watched.sh: timed out after 3000ms');

        return exited(...look);
      }
      case 'tmux_watched.sh session-name':
        return how.sessionGone ? exited(2) : exited(0, 'web');
      case 'rex':
        if (e.init?.timeoutMs !== 3000) throw new Error('Rex asked with no 3 s limit');
        return how.sessionGone ? exited(4) : exited(0, '{"label":"Web"}');
      case 'grep': {
        if (args.at(-1) !== TRANSCRIPT) throw new Error(`a file the mod should not search: ${args.at(-1)}`);
        if (how.titles === 'unreadable') return exited(2);
        const rows = (how.titles ?? []).map((aiTitle) => JSON.stringify({ type: 'ai-title', aiTitle }));

        return rows.length === 0 ? exited(1) : exited(0, rows.join('\n'));
      }
      case 'machine_name.sh':
        return exited(0, 'mbp');
      case 'event_log_note.sh': {
        const [name, who, event = ''] = args;
        if (name !== 'claude_session_done' || who !== WHO) throw new Error(`a line for another log: ${args.join(' ')}`);
        log.push(event);

        return exited(0);
      }
    }
    throw new Error(`a program the mod should not run: ${program}`);
  });
  on('http.fetch', (_, e) => {
    if (e.init?.headers?.['Content-Type'] !== 'application/json') {
      throw new Error(`expected application/json Content-Type, got ${String(e.init?.headers?.['Content-Type'])}`);
    }
    const payload = JSON.parse(String(e.init?.body ?? '')) as {
      token?: string;
      user?: string;
      title?: string;
      message?: string;
    };
    if (payload.token !== 'testtoken' || payload.user !== 'testuser') {
      throw new Error(`unexpected Pushover credentials in payload: ${JSON.stringify(payload)}`);
    }
    posts.push(`${e.init?.method} ${e.url} ${payload.title} | ${payload.message}`);
    // A hook of the test's that throws is skipped, and with nothing beneath
    // it the mod's call rejects: the one way a test makes a `$` call fail.
    if (how.post === 'unreachable') throw new Error('unreachable');
    const status = typeof how.post === 'object' ? how.post.status : (how.post ?? 200);
    const text = typeof how.post === 'object' ? how.post.text : status < 300 ? '{"status":1}' : '';

    return { value: { status, ok: status < 300, headers: {}, text } };
  });
  on('ui.toast', (_, e) => {
    toasts.push(e.text);

    return { value: undefined };
  });
  on('session.id', () => ({ value: SESSION.session_id }));
  on('session.cwd', () => ({ value: SESSION.cwd }));
  on('session.info', () => ({ value: { transcriptPath: TRANSCRIPT } }));
  on('state.get', { plugin: 'engine', key: 'focus' }, () => ({ value: { value: focus, version: 1 } }));
  const name = how.name === undefined ? 'mbp/backend' : how.name;
  on('state.get', { plugin: 'session-rename', key: 'name' }, () => ({
    value: { value: name === 'unheard' ? undefined : name, version: 1 },
  }));
  on('classic.Stop', () => ({}));
  on('turn.start', (_, e) => ({ turnId: e.turnId }));
  on('prompt.submit', (_, e) => ({ text: e.text }));
  on('turn.complete', (_, e) => ({ text: e.answer }));

  // engine.focus from here on. Its change is an event no test can raise, so
  // what register.ts does on a focus-in is not played: a prompt is the input.
  const setFocus = (value: Focus) => {
    focus = value;
  };

  return { log, toasts, posts, ran, clock, setFocus };
};

type Engine$ = Parameters<TestBody>[0];
type Task = { id: string; type: string; status: string; description: string };
type Cron = { id: string; schedule: string; recurring: boolean; prompt: string };

// stop($): the Stop of a turn of the main loop, with these background tasks
// and scheduled wakeups left (none unless given). Not yet the turn's end.
export const stop = ($: Engine$, tasks: Task[] = [], crons: Cron[] = []) =>
  $.classic.Stop({ ...SESSION, stop_hook_active: false, background_tasks: tasks, session_crons: crons });

// over($): the end of a turn, the main loop's unless an agent is named.
export const over = ($: Engine$, reason: 'answer' | 'aborted' | 'error' = 'answer', agentId?: string) =>
  $.turn.complete({ answer: 'ok', durationMs: 900, isAborted: reason === 'aborted', turnId: 't1', reason, agentId });

// ends($): a turn of the main loop as the engine plays it: its Stop, then
// its end.
export const ends = async ($: Engine$, tasks: Task[] = [], crons: Cron[] = []) => {
  await stop($, tasks, crons);
  await over($);
};

// prompts($): a prompt submitted while the session is idle, the person's
// unless another origin is named, and the turn it starts.
export const prompts = async (
  $: Engine$,
  kind: 'composer' | 'bridge' | 'task-notification' | 'scheduled-trigger' = 'composer',
) => {
  await $.prompt.submit({ text: 'go on', wait: false, origin: { kind } });
  await $.turn.start({ text: 'go on', turnId: 't2' });
};

export const MONITOR = { id: 'b5o4', type: 'monitor', status: 'running', description: 'stages' };
export const SHELL = { id: 'bq2x', type: 'shell', status: 'pending', description: 'wait' };
export const BUILD = { id: 'bz7k', type: 'shell', status: 'running', description: 'build' };
export const WAKEUP = { id: 'c1', schedule: '31 2 20 11 *', recurring: false, prompt: '/loop check the run' };
export const DONE = 'stop: done';
export const armed = (said: string) => `push: unwatched, waiter armed (debounce 600s; ${said})`;
export const ARMED = armed('no client attached');
export const OUTSIDE = 'push: none, not in tmux or Rex';
// notDone('monitor'): the line of a turn's end that those tasks hold back.
export const notDone = (tasks: string) => `stop: not done, background tasks running (${tasks}), no push`;
// held(): the line of an end that shells alone hold, and quiet(): the line
// of the wait that then passed with no turn.
export const held = (tasks = 'shell', wait = 600) => `${notDone(tasks)}; waiting if no turn starts in ${wait}s`;
export const quiet = (tasks = 'shell', wait = 600) =>
  `quiet: no turn for ${wait}s with background tasks running (${tasks}), taken for waiting`;
export const HELD = held();
export const QUIET = quiet();
export const WAKING = 'stop: not done, 1 wakeup(s) scheduled, no push';
export const SERVED = 'stop: done beside 1 shell(s) from before the last prompt';
// pushed('done 600s ago ...'): the POST of a push with that body, under the session's name, from that terminal.
export const pushed = (body: string, name = 'mbp/backend', terminal = 'tmux: web') =>
  `POST http://pushover.test/1/messages.json CC: ${name} | ${body} (${terminal})`;
// asked(ran): what the mod asked tmux_watched.sh, of all it ran.
export const asked = (ran: string[]) => ran.filter((r) => r.startsWith('tmux_watched.sh'));
