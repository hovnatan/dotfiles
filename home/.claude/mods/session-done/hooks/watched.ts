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

// Where this claude runs: its tmux pane (tmux_watched.sh finds the server by
// $TMUX, which it inherits) or its Rex pane, which Rex calls a block.
export type Place = { in: 'tmux' | 'Rex'; pane: string };

// tmux_watched.sh's answer, by its exit status 0 to 3, and what it printed;
// Rex's is put in the same words:
//   isWatched     yes | no (said: the evidence)      | gone | failed (said: why)
//   sessionName   yes (said: the pane's session)     | gone | failed
const ANSWERS = ['yes', 'no', 'gone', 'failed'] as const;
export type Answer = { is: (typeof ANSWERS)[number]; said: string };

// When the person last did something at this terminal (ms); null for not yet.
let inputAt: number | null = null;

export async function heardInput($: EngineInterface): Promise<void> {
  inputAt = await $.clock.now();
}

// place($) -> where this claude runs, or the words for a place nothing is
// pushed from by design.
export async function place($: EngineInterface): Promise<Place | string> {
  const tmux = await $.env.get('TMUX');
  if (tmux !== undefined && tmux !== '') {
    // tmux sets $TMUX_PANE beside $TMUX in every pane; without it there is no
    // telling whether claude's window is the one in view, and a guess either
    // way pushes wrongly or never.
    const pane = await $.env.get('TMUX_PANE');
    if (pane === undefined || pane === '') {
      throw new Error(
        '$TMUX is set but $TMUX_PANE is not, so the pane claude runs in is unknown; start claude in a tmux pane, or unset TMUX if it is not in one',
      );
    }

    return { in: 'tmux', pane };
  }

  const block = await $.env.get('REX_BLOCK');
  if (block === undefined || block === '') return 'not in tmux or Rex';

  return { in: 'Rex', pane: block };
}

// No socket is passed: the script's tmux reads $TMUX, as any tmux command
// typed in claude's pane does, and $TMUX's layout stays tmux's own.
async function askTmux($: EngineInterface, what: 'pane' | 'session-name', pane: string): Promise<Answer> {
  const ran = await $.process.run([script($, 'tmux_watched.sh'), what, pane], { timeoutMs: ANSWER_MS });
  const is = ANSWERS[ran.exitCode];
  if (is === undefined) throw new Error(`tmux_watched.sh ${what}: exit ${ran.exitCode}: ${ran.stderr.trim()}`);

  return { is, said: ran.stdout.trim() };
}

// isWatched($, here) -> { is: 'no', said: 'pts/1 not focused, input 41s ago' }
export async function isWatched($: EngineInterface, here: Place): Promise<Answer> {
  if (here.in === 'tmux') return askTmux($, 'pane', here.pane);

  const { value: focus } = await $.state.get({ plugin: 'engine', key: 'focus' });
  const stale = seconds('TMUX_WATCHED_STALE_SECONDS', await $.env.get('TMUX_WATCHED_STALE_SECONDS'), 1800);
  const age = inputAt === null ? null : Math.round(((await $.clock.now()) - inputAt) / 1000);
  const isThere = focus !== 'blurred' && age !== null && age < stale;

  return { is: isThere ? 'yes' : 'no', said: `${focus}, ${age === null ? 'no input yet' : `input ${age}s ago`}` };
}

// The name is the session's now: a rename may have labelled it since claude
// started, or the pane moved.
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
