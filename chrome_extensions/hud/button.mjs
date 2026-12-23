// The toolbar button: its window's name, as the four letters a badge has room
// for and whole in the tooltip, or a "!" while an error waits to be read. It
// shows what session.mjs keeps; the service worker alone paints it.
//
// Chrome keeps a badge per tab, not per window, and drops it as the tab
// navigates, so each tab is painted with its window's, again at each load.
const BADGE_LETTERS = 4;
const DEFAULT_TITLE = 'Window sets';
const NAME_COLOR = '#45556b';
const ERROR_COLOR = '#c2261b';
const NO_TAB_RE = /no tab with id/i;

export function createButton({ action, tabs }, session) {
  async function paint({ id: tabId, windowId }, { windowNames, setError }) {
    const name = windowNames[windowId] ?? '';
    try {
      await Promise.all([
        action.setBadgeText({ tabId, text: setError ? '!' : [...name].slice(0, BADGE_LETTERS).join('') }),
        action.setTitle({ tabId, title: name || DEFAULT_TITLE }),
      ]);
    } catch (err) {
      // Closed since.
      if (!NO_TAB_RE.test(String(err))) {
        throw err;
      }
    }
  }

  async function paintTab(tab) {
    await paint(tab, await session.read());
  }

  // A tab just created or loading has nothing painted on it yet.
  async function paintNewTab(tab) {
    const shown = await session.read();
    if (shown.setError || shown.windowNames[tab.windowId]) {
      await paint(tab, shown);
    }
  }

  async function paintColor() {
    const { setError } = await session.read();
    await action.setBadgeBackgroundColor({ color: setError ? ERROR_COLOR : NAME_COLOR });
  }

  // For chrome.storage.session.onChanged: paints the tabs it makes a difference to.
  async function update({ setError, windowNames }) {
    const { oldValue: before = {}, newValue: after = {} } = windowNames ?? {};
    const differs = ({ windowId }) => setError !== undefined || before[windowId] !== after[windowId];
    const [all, shown] = await Promise.all([tabs.query({}), session.read()]);
    await Promise.all([setError && paintColor(), ...all.filter(differs).map((tab) => paint(tab, shown))]);
  }

  return { paintTab, paintNewTab, paintColor, update };
}
