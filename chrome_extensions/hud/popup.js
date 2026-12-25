import { saveAction, setRows } from './popup_rows.mjs';
import { createSession } from './session.mjs';
import { createWindowNames } from './window_names.mjs';
import { createWindowSets } from './window_sets.mjs';

// Runs the popup on its page (popup.html). `makeNames` and `close` are
// window_names.mjs's and the window's, but for a test.
export async function initPopup(doc, chromeApi, { makeNames = createWindowNames, close = () => window.close() } = {}) {
  const [query, list, empty, form, nameInput, submit, hint, error] = [
    'query',
    'rows',
    'empty',
    'save',
    'name',
    'submit',
    'hint',
    'error',
  ].map((id) => doc.getElementById(id));

  const session = createSession(chromeApi.storage.session);
  const windowSets = createWindowSets(chromeApi, makeNames(session));
  const state = { sets: [], ownName: null, openNames: null };
  let rows = [];
  let selected = 0;
  // The set the user moved to; until they do, the first row is the one selected.
  let movedTo = null;

  function showError(message) {
    error.textContent = message;
  }

  function select(index) {
    selected = index;
    [...list.children].forEach((element, i) => {
      element.setAttribute('aria-selected', String(i === selected));
    });
    const row = list.children[selected];
    row?.scrollIntoView({ block: 'nearest' });
    // The focus stays in the field: this is what a screen reader is told of the row.
    if (row) {
      query.setAttribute('aria-activedescendant', row.id);
    } else {
      query.removeAttribute('aria-activedescendant');
    }
  }

  function moveTo(index) {
    movedTo = rows[index].setId;
    select(index);
  }

  function renderRows() {
    rows = setRows({ ...state, query: query.value });
    list.replaceChildren(
      ...rows.map((row, i) => {
        const element = doc.createElement('div');
        element.id = `row-${i}`;
        element.className = 'row';
        element.setAttribute('role', 'option');
        for (const part of ['text', 'detail']) {
          const span = doc.createElement('span');
          span.className = part;
          span.textContent = row[part];
          element.append(span);
        }
        element.addEventListener('mousemove', () => i !== selected && moveTo(i));
        element.addEventListener('click', (event) => void openSet(row, event));
        return element;
      }),
    );
    query.setAttribute('aria-expanded', String(rows.length > 0));
    const none = state.sets.length > 0 ? 'No set of that name' : 'No sets yet: save this window as the first';
    empty.textContent = rows.length > 0 ? '' : none;
    const kept = rows.findIndex((row) => row.setId === movedTo);
    select(Math.max(kept, 0));
  }

  function renderSave() {
    const action = saveAction({ sets: state.sets, name: nameInput.value });
    submit.textContent = action.label;
    hint.textContent = action.hint;
  }

  // The service worker does it: a new tab or window takes the focus, which closes
  // this popup and ends its script.
  async function run(request) {
    if (submit.disabled) {
      return;
    }
    submit.disabled = true;
    error.textContent = '';
    try {
      const { id: windowId } = await chromeApi.windows.getCurrent();
      await chromeApi.runtime.sendMessage({ ...request, windowId });
      const failed = await session.takeError();
      if (failed) {
        showError(failed);
      } else {
        close();
      }
    } catch (err) {
      showError(err?.message ?? String(err));
    } finally {
      submit.disabled = false;
    }
  }

  // With ⌘ a set gets a window of its own.
  const openSet = ({ setId }, { metaKey }) => run({ type: metaKey ? 'open' : 'load', setId });

  query.addEventListener('input', () => {
    movedTo = null;
    renderRows();
  });
  query.addEventListener('keydown', (event) => {
    if (event.isComposing || rows.length === 0) {
      return;
    }
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      event.preventDefault();
      moveTo((selected + (event.key === 'ArrowDown' ? 1 : rows.length - 1)) % rows.length);
    } else if (event.key === 'Enter') {
      event.preventDefault();
      void openSet(rows[selected], event);
    }
  });
  nameInput.addEventListener('input', renderSave);
  form.addEventListener('submit', (event) => {
    event.preventDefault();
    void run({ type: 'save', name: nameInput.value });
  });

  // The sets show at once, ordered by this window's name as last read; which are
  // open, and its name as it is now, a moment later.
  try {
    const [setError, sets, { windowNames }, win] = await Promise.all([
      session.takeError(),
      windowSets.list(),
      session.read(),
      chromeApi.windows.getCurrent(),
    ]);
    showError(setError);
    state.sets = sets;
    state.ownName = windowNames[win.id] ?? null;
    renderRows();
    renderSave();
    const names = await windowSets.openNames();
    state.ownName = names.get(win.id) ?? null;
    state.openNames = new Set(names.values());
    renderRows();
    if (nameInput.value === '') {
      nameInput.value = state.ownName ?? '';
      renderSave();
    }
  } catch (err) {
    showError(err.message);
  }
}

if (typeof document !== 'undefined') {
  await initPopup(document, chrome);
}
