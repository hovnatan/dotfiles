// This Mac's light or dark, sent to the hosts Rex connects to, where Claude Code's theme
// has nothing else to follow: Rex gives its terminals the new colours, but has no hook or
// event for it (1.0.1), as tmux has.
//
//   const hosts = require('./appearance_hosts.js').create(failure, log);
//   hosts.push('dark')
//
// A host that is off is not alerted, and asked until it answers. One whose script fails is
// alerted and left until the next switch. A host that is itself a Mac follows its own
// appearance and is left alone.
const latest = require('./latest.js');
const rex = require('./rex.js');
const { run } = require('./run.js');

const RETRY_SECONDS = 60;
const TIMEOUT_SECONDS = 30;
const NO_CONNECTION = 255; // ssh's

const SETTLED = 'settled';
const ASK_AGAIN = 'ask again';

// ControlPath: a shared connection that went stale while the Mac slept hangs, as
// ConnectTimeout does not cover it.
const SSH_OPTIONS = ['-oBatchMode=yes', '-oConnectTimeout=10', '-oServerAliveInterval=5', '-oControlPath=none'];
// In sh, whatever the login shell there.
const remote = (mode) => `sh -c '[ "$(uname)" = Darwin ] || exec ~/.dotfiles/scripts/appearance.sh ${mode}'`;

const oneLine = (text) => text.trimEnd().replace(/\s*\n\s*/g, ' / ');

function create({ report }, log) {
  let timer = null;
  const settled = new Map(); // endpoint -> the mode it has, or failed at
  const unreached = new Map(); // endpoint or "rex hosts" -> the error last logged

  function notReached(what, err) {
    const said = oneLine(err);
    if (unreached.get(what) === said) return;
    unreached.set(what, said);
    log(`${what} not reached, asked every ${RETRY_SECONDS} s: ${said}`);
  }

  async function attempt(...command) {
    try {
      return await run(...command);
    } catch (error) {
      report(error);
      return null;
    }
  }

  async function tell(endpoint, mode) {
    const label = `appearance.sh ${mode} on ${endpoint}`;
    settled.delete(endpoint);
    const result = await attempt('/usr/bin/ssh', [...SSH_OPTIONS, endpoint, remote(mode)], {
      label,
      timeout: TIMEOUT_SECONDS,
    });
    if (!result) return ASK_AGAIN;
    if (result.code === NO_CONNECTION) {
      notReached(endpoint, result.err);
      return ASK_AGAIN;
    }
    unreached.delete(endpoint);
    settled.set(endpoint, mode);
    if (result.code !== 0) report(new Error(`${label} failed (exit ${result.code}): ${result.out}${result.err}`));
    else log(`${endpoint}: ${mode}`);
    return SETTLED;
  }

  async function round(mode) {
    const list = await attempt(...rex.command('hosts', '--json'), { label: 'rex hosts', timeout: TIMEOUT_SECONDS });
    if (!list) return ASK_AGAIN;
    if (list.code === rex.NO_SERVER) {
      notReached('rex hosts', list.err);
      return ASK_AGAIN;
    }
    unreached.delete('rex hosts');
    if (list.code !== 0) throw new Error(`rex hosts failed (exit ${list.code}): ${list.out}${list.err}`);
    const told = [];
    for (const host of rex.hostsIn(list.out)) {
      const ssh = host.endpoints.find((endpoint) => /^ssh:\/\/./.test(endpoint));
      if (!ssh) log(`a host with no ssh endpoint is not told: ${JSON.stringify(host.endpoints)}`);
      else if (settled.get(ssh) !== mode) told.push(tell(ssh, mode));
    }
    return (await Promise.all(told)).includes(ASK_AGAIN) ? ASK_AGAIN : SETTLED;
  }

  const push = latest(async (mode) => {
    timer?.stop();
    if ((await round(mode)) === ASK_AGAIN) timer = hs.timer.doAfter(RETRY_SECONDS, () => push(mode));
  }, report);

  return { push };
}

module.exports = { create };
