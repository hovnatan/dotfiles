// Which machine each Rex session is on, for the HUD's Rows. A Rex window's title names its
// session and not the server that holds it, so every server is asked for its sessions:
//
//   scripts/machine_name.sh   --> this Mac's name, asked once
//   rex hosts --json          --> the hosts this Mac's Rex server knows
//   rex ls --json             --> this Mac's sessions
//   rex -S <host> ls --json   --> each host's
//
// A host goes by its label in Rex: label it by its Machine name (scripts/machine_name.sh)
// and it has that machine's color in the HUD.
//
//   sessions.machines('api')  --> ['vm']; [] for a label no server has; ['mbp', 'vm']
//                                 where two have it, which a title cannot tell apart
//   sessions.flush()          once the HUD is shown
//
// machines() answers from the last round and notes the label; flush() starts a round where
// a label noted was not in the last one, or that began REFRESH seconds ago. So a session
// shows its machine from the opening after the one that first lists it. A label found on
// no server (a host was down), or that has since moved, stays so until the next round.
const { script } = require('./repo.js');
const rex = require('./rex.js');
const { must } = require('./run.js');

const REFRESH = 600;
const TIMEOUT = 15; // rex gives a server 5

function create({ log, report }) {
  let machinesOf = new Map();
  let noted = new Set();
  let thisMachine = null;
  let startedAt = 0;
  let running = false;

  // The labels of the sessions on a host, or with none on this Mac. A host that does not
  // answer has none, and that is only logged: a VM that is off is no error.
  async function labelsOn(host) {
    const label = host ? `rex -S ${host} ls` : 'rex ls';
    let out;
    try {
      const command = rex.command(...(host ? ['-S', host] : []), 'ls', '--json');
      out = await must(...command, { label, timeout: TIMEOUT });
    } catch (err) {
      if (!host) throw err;
      log(`rex sessions: ${err.message}`);
      return [];
    }
    return rex.listIn(label, out, 'sessions').map((session) => {
      if (typeof session.label !== 'string') throw new Error(`${label} lists a session with no label`);
      return session.label;
    });
  }

  async function round(labels) {
    const askHosts = rex.command('hosts', '--json');
    if (!thisMachine) {
      const name = (await must(script('machine_name.sh'), [], { label: 'machine_name.sh', timeout: TIMEOUT })).trim();
      if (!/^\S+$/.test(name)) throw new Error(`machine_name.sh wrote no name: ${name}`);
      thisMachine = name;
    }
    const known = rex.hostsIn(await must(...askHosts, { label: 'rex hosts', timeout: TIMEOUT }));
    const hosts = known.map((host) => host.label).filter(Boolean);
    if (hosts.length < known.length) log('rex sessions: a host with no label is not asked');
    const servers = [{ machine: thisMachine }, ...hosts.map((host) => ({ machine: host, host }))];
    const lists = await Promise.all(servers.map(({ host }) => labelsOn(host)));

    const found = new Map([...labels].map((label) => [label, []]));
    lists.forEach((list, i) => {
      for (const label of new Set(list)) found.set(label, [...(found.get(label) ?? []), servers[i].machine].sort());
    });
    machinesOf = found;
    log(`rex sessions: ${found.size} labels on ${servers.length} servers in ${Date.now() - startedAt} ms`);
  }

  return {
    machines(label) {
      noted.add(label);
      return machinesOf.get(label) ?? [];
    },
    async flush() {
      const labels = noted;
      noted = new Set();
      if (running || labels.size === 0) return;
      const isNew = [...labels].some((label) => !machinesOf.has(label));
      if (!isNew && Date.now() - startedAt < REFRESH * 1000) return;
      startedAt = Date.now();
      running = true;
      try {
        await round(labels);
      } catch (err) {
        report(err);
      }
      running = false;
    },
  };
}

module.exports = { create };
