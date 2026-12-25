// Loud failures: fail() logs, alerts and throws; guarded() runs what Hammerspoon calls
// back (whose errors reach only its Console) and alerts one that no fail() has yet.
//
//   const { fail, guarded } = require('./failure.js').create('dock_cycle', log);
//   fail('the Dock is not running')   -> alert "dock_cycle: the Dock is not running"
//   guarded(fn, ...args)              -> true, or false once fn threw; an async fn is
//                                        guarded to its end, and true comes at once
//   defer(fn, ...args)                -> guarded, once what runs now has returned
//   report(err)                       -> alerts an error caught elsewhere

class Alerted extends Error {}

function create(name, log) {
  function fail(message) {
    log(`ERROR ${message}`);
    hs.ui.alert(`${name}: ${message}`).duration(4).show();
    throw new Alerted(`${name}: ${message}`);
  }

  // Alerts a caught error, unless a fail() has.
  function report(err) {
    if (err instanceof Alerted) return;
    if (err?.stack) log(err.stack);
    try {
      fail(err?.message || String(err));
    } catch {
      // fail() has alerted; its throw has no one to go to here.
    }
  }

  function guarded(fn, ...args) {
    try {
      const result = fn(...args);
      if (result instanceof Promise) result.catch(report);
      return true;
    } catch (err) {
      report(err);
      return false;
    }
  }

  const defer = (fn, ...args) => hs.timer.doAfter(0, () => guarded(fn, ...args));

  return { fail, guarded, defer, report };
}

module.exports = { create };
