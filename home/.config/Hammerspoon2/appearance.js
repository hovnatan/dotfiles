// Run scripts/appearance.sh when macOS turns light or dark, so Claude Code's theme and
// zathura turn with it, here and on the hosts Rex connects to (appearance_hosts.js). What
// follows the appearance, and how, is the script's, which also runs by hand and at install.
const latest = require('./latest.js');
const { script } = require('./repo.js');
const { must } = require('./run.js');

const SETTLE = 0.5; // seconds
const TIMEOUT = 30; // seconds

const log = require('./event_log.js').create('appearance');
const failure = require('./failure.js').create('appearance', log);
const hosts = require('./appearance_hosts.js').create(failure, log);

let applied = null;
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
