// Hammerspoon's server on this Mac (home/.config/Hammerspoon2/chrome_names_server.js), held to
// this address by scripts/tests/chrome_hud_window_names_test.mjs.
export const ADDRESS = 'http://127.0.0.1:47891';

const TIMEOUT_MS = 2000;

export class HammerspoonUnreachableError extends Error {
  constructor(cause) {
    super(`Hammerspoon did not answer (${cause.message}). Is it running?`, { cause });
    this.name = 'HammerspoonUnreachableError';
  }
}

// Sends `body` and gives the answer; no answer, or a refusal, is an error whose
// message is fit to show.
export async function post(path, body, fetchFn = fetch) {
  let response;
  try {
    response = await fetchFn(ADDRESS + path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
  } catch (err) {
    throw new HammerspoonUnreachableError(err);
  }
  const answer = await response.json();
  if (!response.ok) {
    throw new Error(`Hammerspoon refused: ${answer.error}`);
  }
  return answer;
}
