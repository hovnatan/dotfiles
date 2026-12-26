// URL dispatcher: Hammerspoon 2 is the default browser; Google Cloud links, AWS console and
// login (CLI sign-in, SSO), work URLs, Slack's own domains and anything clicked in a work
// app (Slack) open in the work Chrome profile, everything else in the default one. Only
// links from outside Chrome hit this. The profiles and work_url_prefixes are the machine's
// own (local_config.js); without them links open with no profile forcing.
const chrome = require('./chrome.js');
const config = require('./local_config.js');

const SELF = hs.appinfo.bundleIdentifier;

const log = require('./event_log.js').create('url_dispatcher');
const { fail, guarded } = require('./failure.js').create('url_dispatcher', log);

const GCLOUD_HOSTS = ['console.cloud.google.com', 'console.developers.google.com', 'shell.cloud.google.com'];

// Hosts that are work whatever the source app, with every subdomain. AWS is work-only, so
// all of it goes there, docs and S3 links included; amazon.com itself (shopping) does not:
//   aws.amazon.com  us-west-2.signin.aws.amazon.com (`aws login`), console
//   amazonaws.com   oidc.us-east-1.amazonaws.com (`aws sso login`), S3
//   awsapps.com     SSO start page <id>.awsapps.com/start
//   aws             AWS's own top-level domain: us-east-1.signin.aws
const WORK_HOSTS = ['slack.com', 'aws.amazon.com', 'amazonaws.com', 'awsapps.com', 'aws'];

// Apps whose links are work links regardless of the URL.
const WORK_APPS = ['com.tinyspeck.slackmacgap'];

const workPrefixes = (config.work_url_prefixes ?? []).map((prefix) => prefix.toLowerCase());

// accounts.google.com serves every Google login: only gcloud's asks for cloud-platform.
const isGcloudAuth = (host, url) => host === 'accounts.google.com' && url.includes('cloud-platform');

const isWorkHost = (host) => WORK_HOSTS.some((work) => host === work || host.endsWith(`.${work}`));

function isWorkURL(url) {
  const lower = url.toLowerCase();
  return workPrefixes.some(
    (prefix) =>
      lower.startsWith(prefix) && (prefix.endsWith('/') || ['', '/', '?', '#'].includes(lower.charAt(prefix.length))),
  );
}

// Whether the link itself is work, from its host and URL alone. To check one, in
// Hammerspoon 2's console:
//   require('./url_dispatcher.js').isWorkLink('x.aws', 'https://x.aws/')
function isWorkLink(host, url) {
  const lower = host.toLowerCase();
  return GCLOUD_HOSTS.includes(lower) || isGcloudAuth(lower, url) || isWorkHost(lower) || isWorkURL(url);
}

// Which app opened the URL: the last one in front that was not this one, which macOS
// activates to deliver it. The callback's own senderPID is always -1 (2.0.0).
let sourceApp = null;

function rememberSource(app) {
  if (app?.bundleID && app.bundleID !== SELF) sourceApp = app.bundleID;
}

rememberSource(hs.application.frontmost());
hs.application.on('didActivate', (app) => guarded(rememberSource, app));

hs.urlevent.httpCallback = (_scheme, host, _params, url) => {
  const work = isWorkLink(host, url) || WORK_APPS.includes(sourceApp);
  log(`${host} from ${sourceApp}: ${work ? 'work' : 'default'} profile`);
  guarded(chrome.open, { profile: work ? config.work_chrome_profile : config.default_chrome_profile, url });
};

// Asked for only where it is another's: macOS puts the question to the user each time.
for (const scheme of ['http', 'https']) {
  if (hs.urlevent.getDefaultHandler(scheme) !== SELF && !hs.urlevent.setDefaultHandler(scheme, SELF)) {
    guarded(fail, `macOS refused to make Hammerspoon 2 the handler of ${scheme}`);
  }
}

module.exports = { isWorkLink };
