// Hammerspoon 2's url_dispatcher.js, chrome.js and local_config.js, against doubles:
// nothing opens.
const assert = require('node:assert/strict');
const { test, finish } = require('./node_runner.js');
const d = require('./hs2_doubles.js');
const { world, settled, tell } = d;

const WORK = 'Work Profile';
const PERSONAL = 'Personal Profile';
const DIR = `${d.HOME}/.config/hammerspoon_local`;
const FILE = `${DIR}/config.json`;
const STATE = `${d.HOME}/Library/Application Support/Google/Chrome/Local State`;
const config = (value) => ({ files: { [DIR]: '', [FILE]: value } });
const CONFIG = JSON.stringify({
  work_chrome_profile: WORK,
  default_chrome_profile: PERSONAL,
  work_url_prefixes: ['https://github.com/someorg'],
});
const ghostty = d.app('com.mitchellh.ghostty', 'Ghostty');

const dispatcher = (front = ghostty, setup = config(CONFIG)) => d.load('url_dispatcher.js', { front, ...setup });

function click(url) {
  hs.urlevent.httpCallback('http', new URL(url).hostname, {}, url, -1);
  return world.tasks
    .at(-1)
    .args.find((arg) => arg.startsWith('--profile-directory='))
    ?.split('=')[1];
}

const HOSTS = {
  [WORK]: [
    'https://us-west-2.signin.aws.amazon.com/v1/authorize?client_id=x',
    'https://docs.aws.amazon.com/cli/',
    'https://aws.amazon.com/',
    'https://oidc.us-east-1.amazonaws.com/authorize?x',
    'https://mybucket.s3.us-east-1.amazonaws.com/file',
    'https://myorg.awsapps.com/start',
    'https://ssoins-7223abcd.portal.us-east-1.app.aws/',
    'https://us-east-1.signin.aws/platform/login',
    'https://app.slack.com/client',
    'https://console.cloud.google.com/home',
    'https://accounts.google.com/o/oauth2/auth?scope=cloud-platform',
    'https://github.com/someorg/repo',
    'https://GitHub.com/SomeOrg/repo',
    'https://github.com/someorg',
    'https://github.com/someorg?tab=repositories',
  ],
  [PERSONAL]: [
    'https://github.com/someorg-personal/repo',
    'https://www.amazon.com/dp/123',
    'https://amazon.com/',
    'https://notaws.amazon.com/',
    'https://notamazonaws.com/',
    'https://example.aws.dev/',
    'https://notslack.com/',
    'https://accounts.google.com/o/oauth2/auth?scope=email',
    'https://github.com/otherorg/repo',
  ],
};

async function main() {
  await test('a link goes by its host and URL', () => {
    const { isWorkLink } = dispatcher();
    for (const [profile, urls] of Object.entries(HOSTS)) {
      for (const url of urls) {
        assert.equal(click(url), profile, url);
        assert.equal(isWorkLink(new URL(url).hostname.toUpperCase(), url), profile === WORK, url);
      }
    }
  });

  await test('anything from Slack goes to work, this app coming to front between them', () => {
    const { isWorkLink } = dispatcher();
    assert.equal(click('https://example.com/'), PERSONAL);
    tell('didActivate', d.slack);
    tell('didActivate', d.app(d.SELF, 'Hammerspoon 2'));
    assert.equal(click('https://example.com/'), WORK);
    assert.equal(isWorkLink('example.com', 'https://example.com/'), false);
    dispatcher(d.slack);
    assert.equal(click('https://example.com/'), WORK, 'in front at load');
  });

  await test('without a config links open with no profile', () => {
    dispatcher(ghostty, {});
    assert.equal(click('https://console.cloud.google.com/home'), undefined);
  });

  await test('the default handler is asked for only where it is another', () => {
    dispatcher();
    assert.equal(world.handlerAsks, 0);
    dispatcher(ghostty, { ...config(CONFIG), handlers: { http: 'other', https: 'other' } });
    assert.deepEqual(world.handlers, { http: d.SELF, https: d.SELF });
  });

  await test('open is run with an empty environment, and Chrome brought forward after', async () => {
    const chrome = d.load('chrome.js', { running: { 'com.google.Chrome': 5 } });
    const opened = chrome.open({ profile: 'Profile 1', url: 'https://x/' });
    const [task] = world.tasks;
    assert.equal(task.path, '/usr/bin/open');
    assert.deepEqual(task.args, ['-nb', 'com.google.Chrome', '--args', '--profile-directory=Profile 1', 'https://x/']);
    assert.deepEqual(task.environment, {});
    task.finish(0);
    await opened;
    d.runTimers(0.2);
    assert.deepEqual(world.activated, ['com.google.Chrome']);
    await assert.rejects(chrome.open({ profile: 'Profile 1' }), /pass the url to open/);
  });

  await test('an open that fails is alerted', async () => {
    dispatcher();
    click('https://example.com/');
    world.tasks[0].finish(1, '', 'LSOpenURLsWithRole() failed\n');
    await settled();
    assert.match(world.alerts.join(), /open failed \(exit 1\): LSOpenURLsWithRole/);
  });

  await test('a config that is there and wrong is alerted and stops the load', () => {
    for (const [setup, said] of [
      [{ links: [DIR] }, /could not read/],
      [{ files: { [DIR]: '' } }, /could not read/],
      [config('{ nope'), /is not JSON/],
      [config('[]'), /holds no object/],
    ]) {
      assert.throws(() => d.load('local_config.js', setup), said);
      assert.equal(world.alerts.length, 1);
    }
  });

  await test('a window title gives the tab and the profile', () => {
    const chrome = d.load('chrome.js');
    for (const [title, tab, profile] of [
      ['Docs - Google Chrome - Alice (a@work.io)', 'Docs', 'Alice (a@work.io)'],
      ['New Tab - Google Chrome (Incognito)', 'New Tab', 'Incognito'],
      ['New Tab - Google Chrome', 'New Tab', null],
      ['a - b - Google Chrome', 'a - b', null],
      ['Docs - Part of group ops - Google Chrome', 'Docs', null],
      ['Meet - Part of group gsuite - Audio playing - Google Chrome - Al', 'Meet', 'Al'],
      ['x - Part of group y - Part of group z - Google Chrome', 'x - Part of group y', null],
      ['Meet - Camera and microphone recording - Google Chrome', 'Meet', null],
      ['Meet - Microphone recording - Pinned - Google Chrome', 'Meet - Pinned', null],
      ['No suffix', 'No suffix', null],
    ]) {
      assert.deepEqual(chrome.parseWindowTitle(title), { title: tab, profile }, title);
    }
    assert.equal(chrome.profileShortName('Alice (a@work.io)'), 'a@work.io');
    assert.equal(chrome.profileShortName('work'), 'work');
  });

  await test('a profile is found by its name, with its color, and read again once rewritten', () => {
    const state = (cache) => JSON.stringify({ profile: { info_cache: cache } });
    const chrome = d.load('chrome.js', {
      files: {
        [STATE]: state({ Default: { name: 'work', profile_color_seed: -16033840 }, 'Profile 1': { name: 'me' } }),
      },
    });
    assert.deepEqual(chrome.profileOfTitle('Alice (work)'), { dir: 'Default', color: '#0b57d0' });
    assert.deepEqual(chrome.profileOfTitle('me'), { dir: 'Profile 1', color: null });
    assert.equal(chrome.profileOfTitle('Incognito'), null);
    world.files[STATE] = state({ Default: { name: 'renamed' } });
    assert.equal(chrome.profileOfTitle('renamed').dir, 'Default');
    world.files[STATE] = state({ Default: { name: 'x', profile_color_seed: 'red' } });
    assert.throws(() => chrome.profileOfTitle('x'), /no integer/);
    delete world.files[STATE];
    assert.equal(chrome.profileOfTitle('x'), null);
  });

  finish();
}

void main();
