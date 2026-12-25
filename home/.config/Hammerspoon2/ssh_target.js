// Which host a terminal is in an ssh session with, from what `ps` and tmux list, and the
// ssh command that uploads a file there over the same connection settings. No hs calls.

// ssh(1)'s options by whether they take a value.
const NO_VALUE = new Set('46AaCfGgKkMNnqsTtVvXxYy');
const WITH_VALUE = new Set('BbcDEeFIiJLlmOopQRSWw');
// A ProxyJump's forwarder (-W), forwards only (-N), a control command (-O), a dump of the
// config or version: no session.
const NO_SESSION = new Set('WNOGV');
const KEEP = new Set('46FiJlp');
// The -o settings that carry over: how to connect, not what to run or forward.
const KEEP_OPTIONS = new Set(
  (
    'addressfamily bindaddress bindinterface canonicaldomains canonicalizehostname certificatefile ciphers ' +
    'connecttimeout controlpath gssapiauthentication hostkeyalgorithms hostname identitiesonly identityfile ' +
    'kexalgorithms macs port preferredauthentications proxycommand proxyjump pubkeyauthentication ' +
    'serveralivecountmax serveraliveinterval stricthostkeychecking user userknownhostsfile'
  ).split(' '),
);

const TMUX_NO_VALUE = new Set('2CDlNuUvV');
const TMUX_WITH_VALUE = new Set('cfLST');

const words = (text) => text.split(/\s+/).filter(Boolean);
const basename = (path) => path?.split('/').at(-1) ?? '';

// The options before a command's first argument, each { name, value }, and that argument.
// null for an option not known: what follows it cannot be told apart.
function parseOptions(argv, noValue, withValue) {
  const options = [];
  let i = 1;
  for (; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--') return { options, rest: argv[i + 1] };
    if (!arg.startsWith('-') || arg === '-') return { options, rest: arg };
    for (let j = 1; j < arg.length; j += 1) {
      const name = arg[j];
      if (withValue.has(name)) {
        let value = arg.slice(j + 1);
        if (!value) {
          i += 1;
          value = argv[i];
        }
        if (!value) return null;
        options.push({ name, value });
        break;
      }
      if (!noValue.has(name)) return null;
      options.push({ name });
    }
  }
  return { options };
}

// { destination, displayHost, sshArgs } of an ssh command line, null for one that is not
// an interactive session.
function parseSsh(argv) {
  if (basename(argv[0]) !== 'ssh') return null;
  const parsed = parseOptions(argv, NO_VALUE, WITH_VALUE);
  if (!parsed?.rest || parsed.options.some(({ name }) => NO_SESSION.has(name))) return null;
  const sshArgs = [];
  let user = null;
  for (const { name, value } of parsed.options) {
    if (name === 'l') user = value;
    const setting = name === 'o' && value.match(/^\s*([a-z0-9]+)/i)?.[1].toLowerCase();
    if (KEEP.has(name) || KEEP_OPTIONS.has(setting)) sshArgs.push(`-${name}`, ...(value ? [value] : []));
  }
  const host = parsed.rest.replace(/^ssh:\/\//, '');
  return {
    destination: parsed.rest,
    displayHost: user && !host.includes('@') ? `${user}@${host}` : host,
    sshArgs,
  };
}

// What `ps -ww -t <tty> -o pid=,ppid=,stat=,args=` wrote, those in the foreground only.
function foreground(psOutput) {
  return psOutput
    .split('\n')
    .map((line) => line.match(/^\s*(\d+)\s+(\d+)\s+(\S+)\s+(.*?)\s*$/))
    .filter((match) => match?.[3].includes('+'))
    .map(([, pid, ppid, , args]) => ({ pid, ppid, argv: words(args) }));
}

// The ssh session in the foreground: of an ssh and the one it started, the first.
function findSsh(processes) {
  const found = processes.map((one) => ({ ...one, target: parseSsh(one.argv) })).filter((one) => one.target);
  const pids = new Set(found.map((one) => one.pid));
  return (found.find((one) => !pids.has(one.ppid)) ?? found[0])?.target ?? null;
}

// The arguments naming the server of the tmux client in the foreground; null without one.
function findTmux(processes) {
  const client = processes.find((one) => basename(one.argv[0]) === 'tmux');
  if (!client) return null;
  const { options } = parseOptions(client.argv, TMUX_NO_VALUE, TMUX_WITH_VALUE) ?? { options: [] };
  return options.filter(({ name }) => 'LS'.includes(name)).flatMap(({ name, value }) => [`-${name}`, value]);
}

// The tty of the pane the client on `clientTty` shows, from
// `tmux list-clients -F '#{client_tty}\t#{pane_tty}'`.
const paneTty = (listing, clientTty) =>
  listing
    .split('\n')
    .map((line) => line.split('\t'))
    .find(([client]) => client === clientTty)?.[1] ?? null;

// ssh's arguments to store its input as ~/screenshots/<name> on the target, write that
// path, and drop the PNGs there over 7 days old, as rshot.fish does.
function uploadArgs({ sshArgs, destination }, name) {
  if (!/^\d+_\d+\.png$/.test(name)) throw new Error(`invalid screenshot name: ${name}`);
  const settings = ['BatchMode=yes', 'ClearAllForwardings=yes', 'RequestTTY=no', 'RemoteCommand=none'];
  const command =
    `mkdir -p ~/screenshots && f=$HOME/screenshots/${name} && cat > "$f" && ` +
    `find ~/screenshots -name '*.png' -mtime +7 -delete && echo "$f"`;
  return ['-T', ...settings.flatMap((setting) => ['-o', setting]), ...sshArgs, '--', destination, command];
}

// The path an upload wrote, its last line; null where that is not one.
function uploadedPath(out) {
  const last = out.trim().split('\n').at(-1).trim();
  return /^\/[\x20-\x7e]*\.png$/.test(last) ? last : null;
}

module.exports = { foreground, findSsh, findTmux, paneTty, uploadArgs, uploadedPath };
