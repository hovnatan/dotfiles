// The order windows were last used in. A window counts as used only once it has kept the
// focus for the Dwell, so a glance at one on the way to another leaves the order as it was:
//
//   focus A (stays) -> B (0.5 s) -> C     order from C: C, A, ..., B
//
// No timer in here: focus() says whether to run one, and dwelled() is called when it ends.
const MAX = 100;

const promote = (id, ids) => [id, ...ids.filter((other) => other !== id)].slice(0, MAX);

function create() {
  let current = null;
  let used = [];
  let glanced = [];

  return {
    // The window `id` has the focus; returns whether its Dwell is to be timed.
    focus(id) {
      current = id;
      glanced = promote(id, glanced);
      return used[0] !== id;
    },
    unfocus(id) {
      if (id === current) current = null;
    },
    dwelled(id) {
      used = promote(id, used);
      return used;
    },
    // Puts a saved order behind what has been used since.
    restore(saved) {
      used = [...used, ...saved.filter((id) => !used.includes(id))].slice(0, MAX);
    },
    isCurrent: (id) => id === current,
    // `ids` in order; one never focused keeps its place among its like.
    sort(ids) {
      const rank = new Map();
      for (const id of [current, ...used, ...glanced]) {
        if (id !== null && !rank.has(id)) rank.set(id, rank.size);
      }
      return [...ids].sort((a, b) => (rank.get(a) ?? rank.size) - (rank.get(b) ?? rank.size));
    },
  };
}

module.exports = { create };
