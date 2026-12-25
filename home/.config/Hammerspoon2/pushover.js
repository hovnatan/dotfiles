// Phone notifications through Pushover:
//
//   const { sent, detail } = await push('Eye break over', 'The 10m break has ended.');
//
// The credentials, shared with home/.claude/mods/session-done/, are kept outside this
// public repo: ~/.config/pushover/user and token, linked there from ~/.dotfiles-private.
// `detail`, which callers log, holds neither.
const DIR = `${hs.fs.homeDirectory()}/.config/pushover`;
const URL = 'https://api.pushover.net/1/messages.json';

// Both, or null where neither file is: the private repo is optional.
function credentials() {
  const [user, token] = ['user', 'token'].map((name) => {
    const path = `${DIR}/${name}`;
    if (!hs.fs.exists(path)) return null;
    const value = hs.fs.read(path).split('\n')[0].trim();
    if (!value) throw new Error(`pushover: ${path} is empty; put the key in it, or remove ${DIR}`);
    return value;
  });
  if (!user && !token) return null;
  if (!user || !token) throw new Error(`pushover: ${DIR}/${user ? 'token' : 'user'} is missing`);
  return { user, token };
}

async function push(title, message) {
  const keys = credentials();
  if (!keys) return { sent: false, detail: `no pushover config (${DIR}) on this machine` };
  const { status, body } = await hs.http.post(URL, JSON.stringify({ ...keys, title, message }), {
    'Content-Type': 'application/json',
  });
  if (status === 200) return { sent: true, detail: 'sent' };
  const safe = body.replaceAll(keys.token, '<token>').replaceAll(keys.user, '<user>');
  return { sent: false, detail: `Pushover answered ${status}: ${safe}` };
}

module.exports = { push };
