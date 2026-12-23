// The names of Chrome's windows, which its extension API neither tells nor
// sets: Hammerspoon does both. The wire contract with
// home/.hammerspoon/chrome_tabs.lua: scripts/tests/chrome_hud_window_names_test.mjs
// holds the two together.
import { post } from './hammerspoon.mjs';

export const NAMES_PATH = '/names';
export const NAMES_RESULT_PATH = '/names/result';
export const NAMES_VERSION = 2;

// It takes about 0.2 s, and minutes where macOS asks whether Hammerspoon may
// control Chrome.
const FIRST_WAIT_MS = 250;
const MAX_WAIT_MS = 1000;
const GIVE_UP_MS = 8000;

// Both give a Map of window id -> name, the named windows of every profile, once
// Hammerspoon has done it, and keep it in `session` (session.mjs).
export function createWindowNames(
  session,
  { fetchFn = fetch, sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms)) } = {},
) {
  async function ask(change) {
    const { ticket } = await post(NAMES_PATH, { version: NAMES_VERSION, ...change }, fetchFn);
    let wait = FIRST_WAIT_MS;
    for (let waited = 0; waited < GIVE_UP_MS; waited += wait, wait = Math.min(wait * 1.5, MAX_WAIT_MS)) {
      await sleep(wait);
      const result = await post(NAMES_RESULT_PATH, { version: NAMES_VERSION, ticket }, fetchFn);
      if (result.error) {
        throw new Error(result.error);
      }
      if (result.ended) {
        const names = new Map(result.windows.map(({ id, name }) => [id, name]));
        await session.setNames(names);
        return names;
      }
    }
    throw new Error('No window names from Hammerspoon. Is macOS asking whether it may control Chrome?');
  }

  return { read: () => ask({}), set: (window, name) => ask({ window, name }) };
}
