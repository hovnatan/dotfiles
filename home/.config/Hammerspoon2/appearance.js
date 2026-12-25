// Run scripts/appearance.sh when macOS turns light or dark, so Claude Code's theme and
// zathura turn with it, here and on the hosts Rex connects to (appearance_hosts.js). What
// follows the appearance, and how, is the script's, which also runs by hand and at install.
//
//   a switch, a wake from sleep (which may have slept through one), a load
//     --> settle timer, SETTLE seconds, restarted by each
//     --> the appearance now; the one applied? done
//     --> appearance_hosts.js push(<mode>) and scripts/appearance.sh <mode>
const latest = require('./latest.js');
const { script } = require('./repo.js');
const { must } = require('./run.js');

const SETTLE = 0.5; // seconds
const TIMEOUT = 30; // seconds; the script takes about 0.1, 0.5 with zathura open

const log = require('./event_log.js').create('appearance');
const failure = require('./failure.js').create('appearance', log);
const hosts = require('./appearance_hosts.js').create(failure, log);

let applied = null; // 'light' | 'dark': what the script last set
let timer = null;

const apply = latest(async (why) => {
  const wanted = hs.hostinfo.interfaceStyle();
  if (wanted === applied) {
    log(`${wanted} already (${why})`);
    return;
  }
  log(`${applied} -> ${wanted} (${why})`);
  hosts.push(wanted);
  await must(script('appearance.sh'), [wanted], { label: `appearance.sh ${wanted}`, timeout: TIMEOUT });
  applied = wanted;
  log(`appearance.sh ${wanted}: done`);
}, failure.report);

function ask(why) {
  timer?.stop();
  timer = hs.timer.doAfter(SETTLE, () => apply(why));
}

hs.hostinfo.on('interfaceStyle', () => ask('switch'));
hs.power.on('systemDidWake', () => ask('wake'));
ask('load');
