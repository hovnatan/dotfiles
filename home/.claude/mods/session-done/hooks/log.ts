// The mod's way to the day's event log and to the person's screen.
//
// In the files register.ts imports, whatever takes `$` is a function
// declaration, never an arrow in a const: the engine follows `$` past an
// import into those alone, and refuses to load the module otherwise.
import type { EngineInterface } from 'claude-code';

export function script($: EngineInterface, name: string): string {
  return `${$.plugin.root}/../../../../scripts/${name}`;
}

function toast($: EngineInterface, text: string): void {
  $.ui.toast(`session-done: ${text}`, { timeoutMs: 15000 });
}

export async function folder($: EngineInterface): Promise<string> {
  const cwd = await $.session.cwd();

  return cwd.slice(cwd.lastIndexOf('/') + 1);
}

export async function note($: EngineInterface, event: string): Promise<void> {
  const who = `${await folder($)} ${(await $.session.id()).slice(0, 8)}`;
  const logged = await $.process.run([script($, 'event_log_note.sh'), 'claude_session_done', who, event]);
  if (logged.exitCode !== 0) toast($, `${logged.stderr.trim()} (at "${event}")`);
}

export const words = (err: unknown): string => (err instanceof Error ? err.message : String(err));

export const seconds = (name: string, value: string | undefined, fallback: number): number => {
  if (value === undefined) return fallback;
  if (!/^[1-9][0-9]*$/.test(value)) throw new Error(`${name} is "${value}", not a whole number of seconds above 0`);

  return Number(value);
};

export async function fail($: EngineInterface, event: string, what: string): Promise<void> {
  await note($, `${event}: FAILED, ${what}`);
  toast($, what);
}
