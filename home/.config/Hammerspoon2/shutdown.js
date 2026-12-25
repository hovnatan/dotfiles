// What to do before a reload or a quit. hs.onShutdown is one slot; the last added here
// runs first, and one that throws does not keep the others from running.
//
//   require('./shutdown.js').add(() => fs.deletePath(temp));
const steps = [];

hs.onShutdown = () => {
  for (const step of steps) {
    try {
      step();
    } catch (err) {
      console.error(`shutdown: ${err?.stack ?? err}`);
    }
  }
};

module.exports = { add: (step) => steps.unshift(step) };
