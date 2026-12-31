// The push to Pushover for a session that is waiting for the person
// (register.ts decides when) and that nobody comes to look at within the
// debounce (CLAUDE_PUSH_DEBOUNCE_SECONDS, default 10 minutes).
//
//   armPush (the session is waiting)
//     |
//     v
//   watched now? --yes--> no push
//     | no
//     v
//   wait: asks again every 5 s
//     |-- seen, or the pane gone -------------> no push
//     |-- cancelPush (a turn started: a prompt,
//     |   a task's notification, a cron) -----> no push; that turn's end
//     |                                         decides
//     '-- 10 min unwatched -------------------> push
//
// Watched means somebody is at the terminal claude's pane is on: watched.ts
// has the rule, for tmux and for Rex. This channel is a deliberate backup to
// Claude Code's own mobile push: it goes by the terminal's focus and input,
// not by claude's idea of presence, and waits out a debounce the native push
// does not have.
//
// One wait at a time, kept in this module's own variables with its timer:
// it lives and dies with the claude process, so quitting claude drops a
// pending push (whoever quit it was there), and so does a crash. Editing
// this mod while a wait is pending drops it too: a reload stops the timer.
//
// Credentials are the first lines of ~/.config/pushover/user and
// ~/.config/pushover/token, which stay OUTSIDE this repo on purpose
// (~/.dotfiles-private/home/.config/pushover/, linked by
// scripts/setup_user_symlinks.sh). No config dir, or a claude outside tmux and
// Rex: nothing is pushed, by design, and the log says which. Neither key is
// ever logged.
import type { EngineInterface } from 'claude-code';
import { fail, folder, note, script, seconds, words } from './log';
import { type Answer, isWatched, type NoPushByDesign, type Place, place, sessionName } from './watched';

const POLL_MS = 5000;

type Here = { at: Place; user: string; token: string; debounce: number; url: string };

type Wait = { here: Here; how: string; since: number; isAsking: boolean; timer: { cancel: () => void } };

let wait: Wait | null = null;

const end = (it: Wait): void => {
  it.timer.cancel();
  if (wait === it) wait = null;
};

const redacted = (here: Here, err: unknown): string =>
  String(err).replaceAll(here.token, '<token>').replaceAll(here.user, '<user>');

async function readSecret($: EngineInterface, path: string): Promise<string | null> {
  if (!(await $.fs.exists(path))) return null;
  const value = ((await $.fs.read(path)).split('\n')[0] ?? '').trim();
  if (value === '') throw new Error(`${path} is empty; put the key in it, or remove the pushover config directory`);

  return value;
}

async function where($: EngineInterface): Promise<{ is: 'found'; here: Here } | NoPushByDesign> {
  const placed = await place($);
  if (placed.is === 'no push by design') return placed;

  const home = await $.env.get('HOME');
  if (home === undefined) throw new Error('HOME is not set, so ~/.config/pushover cannot be found');
  const dir = `${home}/.config/pushover`;
  const userPath = `${dir}/user`;
  const tokenPath = `${dir}/token`;
  const user = await readSecret($, userPath);
  const token = await readSecret($, tokenPath);
  if (user === null && token === null) return { is: 'no push by design', why: 'no pushover config' };
  if (user === null) throw new Error(`${userPath} is missing (while ${tokenPath} exists)`);
  if (token === null) throw new Error(`${tokenPath} is missing (while ${userPath} exists)`);

  const debounce = seconds('CLAUDE_PUSH_DEBOUNCE_SECONDS', await $.env.get('CLAUDE_PUSH_DEBOUNCE_SECONDS'), 600);
  const url = (await $.env.get('CLAUDE_PUSHOVER_URL')) ?? 'https://api.pushover.net/1/messages.json';

  return { is: 'found', here: { at: placed.at, user, token, debounce, url } };
}

const lost = (here: Here, answer: Answer): string | null => {
  if (answer.is === 'gone') return `wait: session or claude's pane ${here.at.pane} gone, no push`;
  if (answer.is === 'failed') return `wait: FAILED, ${answer.said}; no push`;

  return null;
};

// The title Claude Code made up for this session ("Fix login redirect"), or null
// before it has one. `$` has no read of it, so it comes from the transcript,
// which gets the row again and again as it grows:
//   {"type":"ai-title","aiTitle":"Fix login redirect","sessionId":"..."}
// By grep, as a transcript can be tens of MB.
async function autoTitle($: EngineInterface): Promise<string | null> {
  const { transcriptPath } = await $.session.info();
  if (transcriptPath === '') return null;

  const found = await $.process.run(['grep', '-a', '^{"type":"ai-title"', transcriptPath]);
  if (found.exitCode === 1) return null;
  if (found.exitCode !== 0) throw new Error(`the session's title: grep: ${found.stderr.trim()}`);
  const row = found.stdout.trimEnd().split('\n').at(-1) ?? '';
  const { aiTitle } = JSON.parse(row) as { aiTitle?: unknown };
  if (typeof aiTitle !== 'string' || aiTitle === '') throw new Error(`an ai-title row with no title: ${row}`);

  return aiTitle;
}

// What the push calls this session: its Claude Code name, as Remote Control
// shows it ("mbp/backend"). `$` has no read of it; the session-rename mod keeps
// it.
async function called($: EngineInterface): Promise<string> {
  const { value: name } = await $.state.get({ plugin: 'session-rename', key: 'name' });
  if (name === undefined) throw new Error('the session-rename mod, which keeps the session name, is not running');
  if (name !== null) return name;

  const machine = await $.process.run([script($, 'machine_name.sh')]);
  if (machine.exitCode !== 0) throw new Error(machine.stderr.trim());

  return `${machine.stdout.trim()}/${(await autoTitle($)) ?? (await folder($))}`;
}

async function push($: EngineInterface, it: Wait, waited: number, evidence: string): Promise<void> {
  const { here } = it;
  const session = await sessionName($, here.at);
  const over = lost(here, session);
  if (over !== null) return note($, over);
  const name = await called($);

  let failed = '';
  try {
    const sent = await $.http.fetch(here.url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        token: here.token,
        user: here.user,
        title: `CC: ${name}`,
        message: `${it.how} ${here.debounce}s ago and is still unwatched (${here.at.in}: ${session.said})`,
      }),
    });
    if (!sent.ok) {
      failed = `HTTP ${sent.status}`;
    } else {
      let ok = false;
      try {
        const parsed = JSON.parse(sent.text) as { status?: unknown };
        ok = parsed.status === 1;
      } catch {
        ok = false;
      }
      if (!ok) failed = `unexpected response: ${redacted(here, sent.text)}`;
    }
  } catch (err) {
    failed = redacted(here, err);
  }

  return failed === ''
    ? note($, `push: sent via ${here.url} as ${name} after ${waited}s unwatched (${evidence})`)
    : note($, `push: FAILED, ${failed} (${here.url}; ${evidence})`);
}

// A turn may start while the terminal is asked, and a slow
// one may outlast the tick, so each await is followed by "is this wait still the
// one". Nothing may escape: the timer's callback has no caller to tell, and
// under a wait there is nobody to show a toast to, so the log is where a
// failure is said.
async function poll($: EngineInterface, it: Wait): Promise<void> {
  if (wait !== it || it.isAsking) return;
  it.isAsking = true;

  try {
    const seen = await isWatched($, it.here.at);
    if (wait !== it) return;
    const waited = Math.round(((await $.clock.now()) - it.since) / 1000);

    const over = seen.is === 'yes' ? `wait: seen after ${waited}s, no push` : lost(it.here, seen);
    if (over === null && waited < it.here.debounce) return;
    end(it);
    await (over === null ? push($, it, waited, seen.said) : note($, over));
  } catch (err) {
    end(it);
    await note($, `wait: FAILED, ${redacted(it.here, err)}; no push`);
  } finally {
    it.isAsking = false;
  }
}

export async function cancelPush($: EngineInterface, why: string): Promise<void> {
  if (wait === null) return;
  end(wait);
  await note($, `${why}, pending push cancelled`);
}

export async function armPush($: EngineInterface, how: string): Promise<void> {
  if (wait !== null) throw new Error('armPush: a push is pending already; cancelPush comes first');

  let here: Here;
  let seen: Answer;
  try {
    const target = await where($);
    if (target.is === 'no push by design') return note($, `push: none, ${target.why}`);
    here = target.here;
    seen = await isWatched($, here.at);
  } catch (err) {
    return fail($, 'push', words(err));
  }
  if (seen.is === 'yes') return note($, 'push: none, watched now');
  if (seen.is === 'gone') return note($, `push: none, session or claude's pane ${here.at.pane} gone`);
  if (seen.is === 'failed') return fail($, 'push', `${seen.said}, so whether the turn was seen is unknown`);

  const it: Wait = {
    here,
    how,
    since: await $.clock.now(),
    isAsking: false,
    timer: $.clock.every(POLL_MS, () => void poll($, it)),
  };
  wait = it;
  await note($, `push: unwatched, waiter armed (debounce ${here.debounce}s; ${seen.said})`);
}
