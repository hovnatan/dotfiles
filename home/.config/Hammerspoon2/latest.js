// Work that sets a state, run one at a time: asked for while a run is under way, it runs
// once more when that ends, for the last asked alone. So an old state never lands after a
// new one.
//
//   const set = latest(async (mode) => ..., report);
//   set('dark'); set('light'); set('dark')   -> runs 'dark', then 'dark'
//
// A run that fails goes to `report`, and what waits runs all the same.
module.exports = function latest(work, report) {
  let asked = null;
  let running = false;

  return async (...args) => {
    asked = args;
    if (running) return;
    running = true;
    while (asked) {
      const now = asked;
      asked = null;
      try {
        await work(...now);
      } catch (err) {
        report(err);
      }
    }
    running = false;
  };
};
