// The wire contract with home/.hammerspoon/chrome_tabs.lua, which writes each
// message into its event log beside the hud extension's snapshots:
// scripts/tests/chrome_new_tabs_extension_action_log_test.mjs holds the two
// together.
export const ENDPOINT = 'http://127.0.0.1:47891/action';
export const ACTION_VERSION = 1;

const SEND_TIMEOUT_MS = 2000;

// A machine without Hammerspoon (Linux) has nowhere to send to, and one
// reloading it has not for a moment, so a message that does not get there is a
// warning in the worker's console. One Hammerspoon turns away is a broken
// contract and throws.
export async function logAction(message, { fetchFn = fetch, warn = console.warn } = {}) {
  let response;
  try {
    response = await fetchFn(ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ version: ACTION_VERSION, message }),
      signal: AbortSignal.timeout(SEND_TIMEOUT_MS),
    });
  } catch (err) {
    warn(`New Tabs: "${message}" did not reach ${ENDPOINT}: ${err}`);
    return;
  }
  if (!response.ok) {
    throw new Error(`New Tabs: ${ENDPOINT} answered ${response.status} to "${message}"`);
  }
}
