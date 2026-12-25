// What the popup shows of the sets (window_sets.mjs's list()).

const tabs = (count) => `${count} ${count === 1 ? 'tab' : 'tabs'}`;

// The sets that match the text typed: one of that very name first, then this
// window's own, then the rest as the bookmarks have them.
//   ownName     this window's name, or null where it has none
//   openNames   names of the profile's windows, or null while not known
export function setRows({ sets, ownName, openNames, query }) {
  const needle = query.trim().toLowerCase();
  const rank = ({ name }) => (name.toLowerCase() === needle ? 0 : name === ownName ? 1 : 2);
  return sets
    .filter((set) => set.name.toLowerCase().includes(needle))
    .sort((a, b) => rank(a) - rank(b))
    .map((set) => ({
      setId: set.id,
      text: set.name,
      detail: openNames?.has(set.name) ? 'open' : tabs(set.count),
    }));
}

// What saving this window under `name` would do.
export function saveAction({ sets, name }) {
  const existing = sets.find((set) => set.name === name.trim());
  return existing
    ? { label: 'Update', hint: `Replaces the ${tabs(existing.count)} saved in it` }
    : { label: 'Save', hint: '' };
}
