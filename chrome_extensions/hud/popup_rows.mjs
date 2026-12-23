// What the popup shows of the sets (window_sets.mjs's list()).

const tabs = (count) => `${count} ${count === 1 ? 'tab' : 'tabs'}`;

// The sets that match the text typed, one of that very name first.
//   openNames   names of the profile's windows, or null while not known
export function setRows({ sets, openNames, query }) {
  const needle = query.trim().toLowerCase();
  const isExact = (set) => set.name.toLowerCase() === needle;
  return sets
    .filter((set) => set.name.toLowerCase().includes(needle))
    .sort((a, b) => isExact(b) - isExact(a))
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
