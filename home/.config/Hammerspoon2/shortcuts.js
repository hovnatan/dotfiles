// The registry of Hammerspoon's keyboard shortcuts and mouse triggers, which the HUD lists.
//
//   shortcuts.bind(['alt'], '0', { group: 'Global', desc: '...' }, fn)
//   shortcuts.register({ group: 'Ghostty', keys: '⌃V', desc: '...' })
//   shortcuts.list()                   -> [{ group: 'Global', keys, desc, names }, ...]
//   shortcuts.keysFor('eye_break_due') -> '⌥9', of an entry given that `id`
//
// `names` are the words for the modifiers in `keys`, for a search. Hotkeys bound past
// bind() come last, under "Other".
const GLYPHS = { ctrl: '⌃', alt: '⌥', shift: '⇧', cmd: '⌘' };
const SPOKEN = { ctrl: 'ctrl control', alt: 'alt option', shift: 'shift', cmd: 'cmd command' };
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

const namesOf = (keys) =>
  Object.keys(GLYPHS)
    .filter((mod) => keys.includes(GLYPHS[mod]))
    .map((mod) => SPOKEN[mod])
    .join(' ');

function list() {
  const registered = new Set(entries.map((entry) => entry.keys));
  const others = hs.hotkey
    .getHotkeys()
    .map(({ mods, key, message }) => ({
      group: 'Other',
      keys: combo(mods, String(key)),
      desc: message || '(unlabeled hotkey)',
    }))
    .filter(({ keys }) => !registered.has(keys));
  return [...entries, ...others].map(({ group, keys, desc }) => ({ group, keys, desc, names: namesOf(keys) }));
}

module.exports = { register, bind, keysFor, list };
