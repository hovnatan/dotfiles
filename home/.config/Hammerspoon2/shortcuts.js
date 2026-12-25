// The registry of Hammerspoon's keyboard shortcuts and mouse triggers, which the HUD lists.
//
//   shortcuts.bind(['alt'], '0', { group: 'Global', desc: '...' }, fn)
//   shortcuts.register({ group: 'Ghostty', keys: '⌃V', desc: '...' })
//   shortcuts.list()                   -> [{ name: 'Global', items: [{ keys, desc }, ...] }, ...]
//   shortcuts.keysFor('eye_break_due') -> '⌥9', of an entry given that `id`
//
// Groups list in the order they were first registered; hotkeys bound past bind() come
// last, under "Other".
const GLYPHS = { ctrl: '⌃', alt: '⌥', shift: '⇧', cmd: '⌘' };
const KEY_NAMES = {
  escape: 'Esc',
  return: '↩',
  tab: '⇥',
  space: 'Space',
  delete: '⌫',
  forwarddelete: '⌦',
  up: '↑',
  down: '↓',
  left: '←',
  right: '→',
};

const entries = [];

function combo(mods, key) {
  for (const mod of mods) if (!GLYPHS[mod]) throw new Error(`shortcuts: unknown modifier ${mod}`);
  const shown = KEY_NAMES[key] ?? (key.length === 1 || /^f\d+$/.test(key) ? key.toUpperCase() : key);
  return (
    Object.keys(GLYPHS)
      .filter((mod) => mods.includes(mod))
      .map((mod) => GLYPHS[mod])
      .join('') + shown
  );
}

function register({ group, keys, desc, id }) {
  for (const [name, value] of Object.entries({ group, keys, desc })) {
    if (typeof value !== 'string' || !value) throw new Error(`shortcuts: ${name} must be a non-empty string`);
  }
  if (id && entries.some((entry) => entry.id === id)) throw new Error(`shortcuts: id ${id} is registered twice`);
  entries.push({ group, keys, desc, id });
}

function bind(mods, key, { group, desc, id }, pressed, released = null) {
  const keys = combo(mods, key);
  const hotkey = hs.hotkey.bind(mods, key, pressed, released, null);
  if (!hotkey) throw new Error(`could not bind ${keys}: something else holds that shortcut`);
  register({ group, keys, desc, id });
  return hotkey;
}

function keysFor(id) {
  const entry = entries.find((one) => one.id === id);
  if (!entry) throw new Error(`shortcuts: nothing registered as ${id}`);
  return entry.keys;
}

function list() {
  const groups = new Map();
  const add = (group, item) => groups.set(group, [...(groups.get(group) ?? []), item]);
  for (const { group, keys, desc } of entries) add(group, { keys, desc });
  const registered = new Set(entries.map((entry) => entry.keys));
  for (const { mods, key, message } of hs.hotkey.getHotkeys()) {
    const keys = combo(mods, String(key));
    if (!registered.has(keys)) add('Other', { keys, desc: message || '(unlabeled hotkey)' });
  }
  return [...groups].map(([name, items]) => ({ name, items }));
}

module.exports = { register, bind, keysFor, list };
