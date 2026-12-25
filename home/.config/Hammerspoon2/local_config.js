// Machine-private settings (Chrome profiles, work URLs, machine colors), kept out of this
// public repo in ~/.config/hammerspoon_local/config.json, a directory the installer links
// from the private one (scripts/setup_user_symlinks.d/private.sh). Only a missing one is
// optional: anything else wrong with it would quietly turn off profile routing.
//
//   { "work_chrome_profile": "Default", "default_chrome_profile": "Profile 1",
//     "work_url_prefixes": ["https://github.com/someorg"],
//     "machine_colors": { "vm": "#0b57d0" },
//     "chrome_profile_emblems": { "me@work.example": { "text": "work", "color": "#d93025" } } }
//
// The last goes by the profile's name as Chrome's window titles end in it: "Me (<name>)".
const DIR = `${hs.fs.homeDirectory()}/.config/hammerspoon_local`;
const FILE = `${DIR}/config.json`;

const log = require('./event_log.js').create('local_config');
const { fail } = require('./failure.js').create('local_config', log);

function load() {
  if (!hs.fs.exists(DIR) && !hs.fs.isSymlink(DIR)) {
    log(`no ${DIR}: links open in Chrome with no profile forcing`);
    return {};
  }
  const text = hs.fs.exists(FILE) ? hs.fs.read(FILE) : null;
  if (typeof text !== 'string') fail(`could not read ${FILE} (fix it, or remove the link ${DIR})`);
  let config;
  try {
    config = JSON.parse(text);
  } catch (err) {
    fail(`${FILE} is not JSON: ${err.message}`);
  }
  if (typeof config !== 'object' || config === null || Array.isArray(config)) fail(`${FILE} holds no object`);
  log(`loaded ${FILE}`);
  return config;
}

module.exports = load();
