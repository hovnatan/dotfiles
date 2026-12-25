// Per-module event log, the repo's rule for anything that runs on its own (AGENTS.md):
//
//   const log = require('./event_log.js').create('dock_cycle');
//   log('walk: 7 windows')
//   -> <dotfiles>/.logs/20261226_091502_dock_cycle/events.log
//      2026-12-26T09:15:09.975Z walk: 7 windows
//
// One directory per module per load, named by its UTC load time.
const repo = require('./repo.js');

// The UTC time now, as files are named by it: 20261226_091502.
const stamp = () => new Date().toISOString().slice(0, 19).replace(/[-:]/g, '').replace('T', '_');

function create(name) {
  const dir = `${repo.root}/.logs/${stamp()}_${name}`;
  if (!hs.fs.mkdir(dir)) throw new Error(`event_log: cannot make ${dir}`);
  const file = `${dir}/events.log`;
  return (message) => {
    if (!hs.fs.append(file, `${new Date().toISOString()} ${message}\n`)) {
      throw new Error(`event_log: cannot write ${file}`);
    }
  };
}

// Removes old logs; the script does so once a day, however often it is asked.
function prune() {
  hs.task
    .create(repo.script('prune_logs.sh'), [], (code) => {
      if (code !== 0) hs.ui.alert(`event_log: prune_logs.sh failed (exit ${code})`).duration(4).show();
    })
    .start();
}

module.exports = { create, prune, stamp };
