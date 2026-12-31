// Is somebody looking at this claude, and which tmux or Rex session is it in:
// asked of the terminal it runs in.
//
//   tmux   scripts/tmux_watched.sh, whose header has the rule: a client shows
//          the pane, is focused, and gave input in the last 30 minutes
//   Rex    the same rule, from what Claude Code is told: Rex has no call that
//          says who looks (1.0.1), but sends a pane focus reports as its tab
//          or the app comes and goes. engine.focus holds the last one. Input
//          is the last focus-in or prompt typed here, which is less than tmux
//          sees: typing left unsent and scrolling go unheard.
//            Focus alone is not believed, as in tmux: a client that drops
//          (the Mac asleep) sends no focus-out.
//            No report comes at the start, so a claude typed into the tab in
//          front is "unknown" until that tab is first left: with a prompt
//          lately, that counts as focused. The price: one started in a tab
//          nobody has opened, with its prompt, reads as watched too.
//   other  nothing is pushed: whether its focus reports arrive is unknown
//
// A claude in tmux in Rex is tmux's.
import type { EngineInterface } from 'claude-code';
import { script, seconds } from './log';

// The terminal answers in about 20 ms. One that does not within this has
// hung, and the turn's end is not held for the 30 s a process is given by
// default.
const ANSWER_MS = 3000;

export type Place = { in: 'tmux' | 'Rex'; pane: string };

export type NoPushByDesign = { is: 'no push by design'; why: string };

const ANSWER_BY_EXIT_STATUS = ['yes', 'no', 'gone', 'failed'] as const;
export type Answer = { is: (typeof ANSWER_BY_EXIT_STATUS)[number]; said: string };

let inputAt: number | null = null;

export async function heardInput($: EngineInterface): Promise<void> {
  inputAt = await $.clock.now();
}

export async function place($: EngineInterface): Promise<{ is: 'found'; at: Place } | NoPushByDesign> {
  const tmux = await $.env.get('TMUX');
  if (tmux !== undefined && tmux !== '') {
    const pane = await $.env.get('TMUX_PANE');
    if (pane === undefined || pane === '') {
      throw new Error(
        '$TMUX is set but $TMUX_PANE is not, so the pane claude runs in is unknown; start claude in a tmux pane, or unset TMUX if it is not in one',
      );
    }

    return { is: 'found', at: { in: 'tmux', pane } };
  }

  const block = await $.env.get('REX_BLOCK');
  if (block === undefined || block === '') return { is: 'no push by design', why: 'not in tmux or Rex' };

  return { is: 'found', at: { in: 'Rex', pane: block } };
}

async function askTmux($: EngineInterface, what: 'pane' | 'session-name', pane: string): Promise<Answer> {
  const ran = await $.process.run([script($, 'tmux_watched.sh'), what, pane], { timeoutMs: ANSWER_MS });
  const is = ANSWER_BY_EXIT_STATUS[ran.exitCode];
  if (is === undefined) throw new Error(`tmux_watched.sh ${what}: exit ${ran.exitCode}: ${ran.stderr.trim()}`);

  return { is, said: ran.stdout.trim() };
}

export async function isWatched($: EngineInterface, here: Place): Promise<Answer> {
  if (here.in === 'tmux') return askTmux($, 'pane', here.pane);

  const { value: focus } = await $.state.get({ plugin: 'engine', key: 'focus' });
  const stale = seconds('TMUX_WATCHED_STALE_SECONDS', await $.env.get('TMUX_WATCHED_STALE_SECONDS'), 1800);
  const age = inputAt === null ? null : Math.round(((await $.clock.now()) - inputAt) / 1000);
  const isThere = focus !== 'blurred' && age !== null && age < stale;

  return { is: isThere ? 'yes' : 'no', said: `${focus}, ${age === null ? 'no input yet' : `input ${age}s ago`}` };
}

export async function sessionName($: EngineInterface, here: Place): Promise<Answer> {
  if (here.in === 'tmux') return askTmux($, 'session-name', here.pane);

  const ran = await $.process.run(['rex', '--autostart=false', 'session', 'inspect', here.pane, '--json'], {
    timeoutMs: ANSWER_MS,
  });
  if (ran.exitCode !== 0) return { is: 'failed', said: `rex session inspect: ${ran.stderr.trim()}` };
  const { label } = JSON.parse(ran.stdout) as { label?: unknown };
  if (typeof label !== 'string') return { is: 'failed', said: 'rex session inspect names no label' };

  return { is: 'yes', said: label };
}
