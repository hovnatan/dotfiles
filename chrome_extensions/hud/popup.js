import { saveAction, setRows } from './popup_rows.mjs';
import { createSession } from './session.mjs';
import { createWindowNames } from './window_names.mjs';
import { createWindowSets } from './window_sets.mjs';

const [query, list, empty, form, nameInput, submit, hint, error] = [
  'query',
  'rows',
  'empty',
  'save',
  'name',
  'submit',
  'hint',
  'error',
].map((id) => document.getElementById(id));

const session = createSession(chrome.storage.session);
const windowSets = createWindowSets(chrome, createWindowNames(session));
const state = { sets: [], openNames: null };
let rows = [];
let selected = 0;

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

function renderRows() {
  rows = setRows({ ...state, query: query.value });
  list.replaceChildren(
    ...rows.map((row, i) => {
      const element = document.createElement('div');
      element.id = `row-${i}`;
      element.className = 'row';
      element.setAttribute('role', 'option');
      for (const part of ['text', 'detail']) {
        const span = document.createElement('span');
        span.className = part;
        span.textContent = row[part];
        element.append(span);
      }
      element.addEventListener('mousemove', () => i !== selected && select(i));
      element.addEventListener('click', (event) => void openSet(row, event));
      return element;
    }),
  );
  query.setAttribute('aria-expanded', String(rows.length > 0));
  const none = state.sets.length > 0 ? 'No set of that name' : 'No sets yet: save this window as the first';
  empty.textContent = rows.length > 0 ? '' : none;
  select(Math.min(selected, Math.max(rows.length - 1, 0)));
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
    const { id: windowId } = await chrome.windows.getCurrent();
    await chrome.runtime.sendMessage({ ...request, windowId });
    const failed = await session.takeError();
    if (failed) {
      showError(failed);
    } else {
      window.close();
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
  selected = 0;
  renderRows();
});
query.addEventListener('keydown', (event) => {
  if (event.isComposing || rows.length === 0) {
    return;
  }
  if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
    event.preventDefault();
    select((selected + (event.key === 'ArrowDown' ? 1 : rows.length - 1)) % rows.length);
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

// The sets show at once; which are open, and this window's name, a moment later.
try {
  showError(await session.takeError());
  state.sets = await windowSets.list();
  renderRows();
  renderSave();
  const [names, win] = await Promise.all([windowSets.openNames(), chrome.windows.getCurrent()]);
  state.openNames = new Set(names.values());
  renderRows();
  if (nameInput.value === '') {
    nameInput.value = names.get(win.id) ?? '';
    renderSave();
  }
} catch (err) {
  showError(err.message);
}
