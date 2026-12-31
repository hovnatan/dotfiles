// session-rename -- /rename names a session inside the folder its name is in,
// and /clear leaves it the folder alone.
//
// A name reads <machine>/<folders...>/<what>, and a /rename changes the
// <what> only (the machine here is "mbp"):
//
//   session is                 typed             runs as
//   mbp/backend/bug-441-fix    /rename           /rename mbp/backend/<made up>
//   mbp/backend                /rename           /rename mbp/backend/<made up>
//   (no name, or not mbp/...)  /rename           /rename mbp/<made up>
//   any                        /rename foo       /rename mbp/foo
//   any                        /rename mbp/x/y   as typed
//
//   session is                 typed             is then
//   mbp/backend/bug-441-fix    /clear            mbp/backend
//   mbp/backend                /clear            mbp/backend   (nothing to drop)
//   (no name, or not mbp/...)  /clear            as it was
//
// A typed name says where it goes itself, so only the machine is put in
// front of it; a made-up one stays in the folder the session is in. The
// folder is what carries over a /clear: the <what> named the work that was
// cleared, so it goes with it, and the next /rename names the new work.
//
// The part right after the machine is always a folder, never a <what>: a
// session starts as `claude -n mbp/backend` (the tmux-session skill), named
// for its tmux session, and the first /rename goes under that. The name alone
// cannot say which of the two a second part is, so the rule holds for all of
// them: a session that had no name gets mbp/<made up>, and that made-up name
// is its folder from then on (the next is mbp/<made up>/<made up>, and no
// deeper after it). `/rename <folder>/<what>` puts it elsewhere.
//
//   classic.SessionStart      \
//   classic.UserPromptSubmit --(session_title)--> $.state name
//                                                     |
//   /rename --> command.run: folder of name + made-up name --> core's /rename
//                   |                                 |
//                   |           event_log_note.sh: "<id>: 'old' -> 'new'"
//                   v
//       no name to give: "Not renamed: <why>", and no command runs
//
//   /clear --> command.run: core's /clear, then the folder of the name
//                   |
//                   v  (a timer: once the /clear has ended)
//       $.command.run: /rename <folder> --> core's /rename, as if typed
//                                                 |
//                   event_log_note.sh: "<id>: 'old' -> 'new' (/clear)"
//
// Why /clear renames by running /rename, which leaves a "/rename mbp/backend"
// row at the top of the cleared conversation: a session start may answer
// with a title (`sessionTitle`), but core does not take that title over a name
// the session already has (the name stayed; Claude Code 2.1.328). /rename is the one
// thing here that sets a name over a name.
//
// Why the mod makes the name up itself: core's /rename makes one up and
// applies it in the same step, and in a terminal says nothing a hook can
// read (its answer is `{ ref }`, no text; Claude Code 2.1.328).
//
// What it is made up from: what was said, as text, first words and latest,
// put to Sonnet in one request. Not a fork of the conversation: a session
// just resumed has nothing to fork until a turn ends, so a /rename typed
// first thing got no name, and a fork reads the whole conversation at the
// session's own model.
//
// Why the name is remembered, and from two events: `$` has no read of the
// session's name, and these two inputs are all that carry it. The prompt's
// has it at every prompt; the session start's has it before the first one,
// which is where a /rename typed first thing after `claude --resume` finds
// its folder. A name set from elsewhere since the last of them (Remote
// Control) is not known here until the next.
//
// When there is no name to give (nothing said yet, an API error, a reply
// that is not a name, a machine with no name), nothing is renamed and the
// command's answer says why. Core is never left to make the name up: its
// name has no machine and no folder, the next prompt would remember that
// one, and the folder would be gone for every /rename after it. Right after
// a /clear it even names the session for the /clear it has just read,
// "clear-conversation".
//
// Loaded by CLAUDE_CODE_PLUGIN_DIRS in home/.claude/settings.json. The
// machine's name is scripts/machine_name.sh's, and each rename is a line in
// ~/.dotfiles/.logs/<day>_claude_session_rename/events.log.

import type { EngineInterface, Register } from 'claude-code';
import { atom, read } from 'claude-code';

// Written out as a const of this file because the engine takes $.state.set's
// reference only that way (not as current.ref), so that what a module writes
// can be listed without running it.
const NAME_KEPT = { plugin: 'session-rename', key: 'name' } as const;
const current = atom(NAME_KEPT, null);

const MIN_WORDS = 2;
const MAX_WORDS_ASKED = 5;
const EXTRA_WORDS_ACCEPTED = 1;

const ASK =
  `Name the conversation above for a session list: ${MIN_WORDS} to ${MAX_WORDS_ASKED} lowercase words joined ` +
  'by hyphens (fix-login-redirect), about what it is doing. Answer with the name ' +
  'alone: no punctuation, no explanation.';

const OPENING = 4;
const LATEST = 24;
const CHARS_KEPT_PER_MESSAGE = 400;

const isName = (text: string): boolean => {
  const count = text.split('-').length;

  return /^[a-z0-9]+(-[a-z0-9]+)*$/.test(text) && count >= MIN_WORDS && count <= MAX_WORDS_ASKED + EXTRA_WORDS_ACCEPTED;
};

const BY_HAND = '/rename <name> sets one.';

const folderOf = (name: string | null, machine: string): string => {
  if (!name?.startsWith(`${machine}/`)) return `${machine}/`;

  const under = name.slice(machine.length + 1);
  if (under === '') return name;

  return under.includes('/') ? name.slice(0, name.lastIndexOf('/') + 1) : `${name}/`;
};

const clearedOf = (name: string | null, machine: string): string | null => {
  if (!name?.startsWith(`${machine}/`)) return null;

  const folder = folderOf(name, machine).slice(0, -1);

  return folder === name || folder === machine ? null : folder;
};

// Text alone: no tool calls or results, and none of what the engine adds in
// tags (<system-reminder>, a slash command's <command-name> rows).
const said = (
  messages: readonly { role: string; content: readonly { type: string; [k: string]: unknown }[] }[],
): string[] => {
  const lines = messages.flatMap((m) =>
    m.content.flatMap((b) => {
      const text = b.type === 'text' && typeof b.text === 'string' ? b.text.trim() : '';

      return text === '' || text.startsWith('<') ? [] : [`${m.role}: ${text.slice(0, CHARS_KEPT_PER_MESSAGE)}`];
    }),
  );

  return lines.length <= OPENING + LATEST ? lines : [...lines.slice(0, OPENING), '[...]', ...lines.slice(-LATEST)];
};

// Declared out here because the engine follows `$` into a function of the
// file's top level and no other.
const script = ($: EngineInterface, name: string): string => `${$.plugin.root}/../../../../scripts/${name}`;

const renamed = async ($: EngineInterface, old: string | null, name: string, why: string): Promise<void> => {
  await $.state.set(NAME_KEPT, name);

  const line = `${await $.session.id()}: '${old ?? ''}' -> '${name}'${why}`;
  const logged = await $.process.run([script($, 'event_log_note.sh'), 'claude_session_rename', line]);
  if (logged.exitCode !== 0) {
    $.ui.toast(`the rename is not in the log: ${logged.stderr.trim()}`);
  }
};

// The engine keeps a mod's own run from the mod's own hooks, so the /rename
// hook below never sees this one: it is remembered and logged here.
const cut = async ($: EngineInterface, old: string, name: string): Promise<void> => {
  try {
    await $.command.run({ command: 'rename', args: name });
  } catch (refused) {
    $.ui.toast(`the session keeps its name, ${old}: /rename ${name} after the /clear did not run. ${String(refused)}`);

    return;
  }

  await renamed($, old, name, ' (/clear)');
};

export const register: Register = (on) => {
  on('classic.SessionStart', async ($, e, next) => {
    await $.state.set(NAME_KEPT, e.session_title ?? null);
    return next(e);
  });

  on('classic.UserPromptSubmit', async ($, e, next) => {
    await $.state.set(NAME_KEPT, e.session_title ?? null);
    return next(e);
  });

  on('command.run', { command: 'clear' }, async ($, e, next) => {
    const done = await next(e);

    const old = await read($, current);
    if (old === null) return done;

    const asked = await $.process.run([script($, 'machine_name.sh')]);
    if (asked.exitCode !== 0) {
      $.ui.toast(`the session keeps its name, ${old}: no machine name to read it by. ${asked.stderr.trim()}`);

      return done;
    }

    const name = clearedOf(old, asked.stdout.trim());
    if (name === null) return done;

    // From a timer, not from here: the engine refuses a command run inside a
    // command's hook, which holds the turn that run would wait for. The run
    // is queued, and happens once this /clear has ended and the session idles.
    $.clock.after(0, () => void cut($, old, name));

    return done;
  });

  on('command.run', { command: 'rename' }, async ($, e, next) => {
    const kept = (why: string) => ({ text: `Not renamed: ${why}`, isTextDisplayOnly: true as const });

    const asked = await $.process.run([script($, 'machine_name.sh')]);
    if (asked.exitCode !== 0) return kept(`no machine name to put in front. ${asked.stderr.trim()}`);
    const machine = asked.stdout.trim();
    const old = await read($, current);

    let name = e.args.trim();
    if (name === '') {
      const lines = said(await $.session.messages({ as: 'api' }));
      if (lines.length === 0) return kept(`nothing said yet to name. ${BY_HAND}`);

      // The alias, not an id: the newest Sonnet, whichever that is.
      const made = await $.model.complete({
        model: 'sonnet',
        prompt: `<conversation>\n${lines.join('\n\n')}\n</conversation>\n\n${ASK}`,
        maxTokens: 40,
      });
      if (!made.isAnswered) return kept(`no name from the model (${made.reason}). ${BY_HAND}`);

      const what = made.text.trim();
      if (!isName(what)) return kept(`the model's answer is not a name ("${what.slice(0, 40)}"). ${BY_HAND}`);

      name = folderOf(old, machine) + what;
    } else if (!name.startsWith(`${machine}/`)) {
      name = `${machine}/${name}`;
    }

    const done = await next({ ...e, args: name });
    await renamed($, old, name, '');

    return done;
  });
};
