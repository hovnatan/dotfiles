// Hammerspoon 2 doubles for the tests of home/.config/Hammerspoon2/: the Dock, the tap,
// timers, and windows whose focus() sends the focus events the real one does. `world`
// holds what a test set up and what the modules did.
const assert = require('node:assert/strict');
const path = require('node:path');
const { repo } = require('./node_runner.js');

const config = path.join(repo, 'home/.config/Hammerspoon2');
const CHROME = 'com.google.Chrome';
const SLACK = 'com.tinyspeck.slackmacgap';
const TYPES = {
  leftMouseDown: 1,
  leftMouseUp: 2,
  rightMouseDown: 3,
  keyDown: 10,
  keyUp: 11,
  flagsChanged: 12,
  otherMouseDown: 25,
  otherMouseUp: 26,
  otherMouseDragged: 27,
};
const HOME = '/home/me';
const SELF = 'net.tenshu.Hammerspoon-2';
const world = {};

const app = (bundleID, name) => ({
  bundleID,
  name,
  bundlePath: `/Applications/${name}.app/`,
  activate: () => world.activated.push(bundleID),
});
const chrome = app(CHROME, 'Google Chrome');
const slack = app(SLACK, 'Slack');

// An icon of the Dock, on a 1920 x 1080 screen: up its top is at y 994, hidden at 1085.
const icon = (title, x, y = 994, subrole = 'AXApplicationDockItem') => ({
  title,
  subrole,
  frame: { x, y, w: 65, h: 81 },
});

const window = (id, extra = {}) => ({
  id,
  title: `Window ${id}`,
  role: 'AXWindow',
  spaces: [{ id: 1 }],
  application: chrome,
  isMinimized: false,
  focus() {
    world.focused.push(id);
    world.duringFocus?.();
    if (world.focusFails) return false;
    focusEvents(id);
    return true;
  },
  ...extra,
});

// The focus goes to the window `id`, or with none to the desktop.
function focusEvents(id) {
  if (world.hasFocus) world.onWindow.windowUnfocused({ id: world.hasFocus });
  world.hasFocus = id;
  if (id) world.onWindow.windowFocused(find(id));
}

// Notes what each set...() was given, by the name after "set".
function httpServer() {
  const server = {};
  const chain = new Proxy(server, {
    get: (_target, name) => (value) => {
      server[name.replace(/^set/, '')] = value ?? true;
      return chain;
    },
  });
  world.servers.push(server);
  return chain;
}

const find = (id) => world.windows.find((win) => win.id === id) ?? null;

// A command run.js starts: world.tasks gets { path, args, timeout, environment, running },
// its end told with finish(code, out, err) or timeOut(). ps, windows.js's, ends by itself.
function runAsync(shell, [, , , out, err, command, ...args], { timeout, environment }) {
  assert.equal(shell, '/bin/sh');
  if (command === '/bin/ps' && args.includes('lstart=,comm=')) {
    world.files[out] = world.ps;
    return Promise.resolve({ exitCode: 0 });
  }
  return new Promise((resolve, reject) => {
    const task = { path: command, args, timeout, environment, running: true };
    const end = (settle) => {
      assert(task.running, 'ended twice');
      task.running = false;
      settle();
    };
    task.finish = (code, stdout = '', stderr = '') =>
      end(() => {
        Object.assign(world.files, { [out]: stdout, [err]: stderr });
        const result = { exitCode: code, stdout: '', stderr: '', reason: 'exit' };
        if (code === 0) resolve(result);
        else reject(Object.assign(new Error('exited'), result));
      });
    task.timeOut = () => end(() => reject(Object.assign(new Error('timed out'), { code: 'ETIMEDOUT' })));
    world.tasks.push(task);
    if (world.startFails) {
      world.startFails = false;
      end(() => reject(Object.assign(new Error('could not be started'), { reason: 'launchFailed' })));
    }
  });
}

// The one command under way whose path and arguments include `what`.
const running = (what) => {
  const task = world.tasks.find((one) => one.running && [one.path, ...one.args].join(' ').includes(what));
  assert(task, `no ${what} running`);
  return task;
};

// Lets what waits on promises run.
const settled = async () => {
  for (let i = 0; i < 3; i += 1) await new Promise((resolve) => setImmediate(resolve));
};

// What the module asked to be told of `name`, told.
const tell = (name, ...args) => {
  for (const fn of world.listeners[name] ?? []) fn(...args);
};
const on = (name, fn) => {
  world.listeners[name] = [...(world.listeners[name] ?? []), fn];
};

function stubHs() {
  const list = {
    role: 'AXList',
    attributeValue(name) {
      if (name === 'AXOrientation') return world.orientation;
      world.selectedReads += 1;
      return world.selected ? [world.selected] : [];
    },
  };
  return {
    appinfo: { configDir: config, bundleIdentifier: SELF },
    fs: {
      homeDirectory: () => HOME,
      tempDirectory: () => '/tmp/',
      pathToAbsolute: (p) => p,
      mkdir: () => true,
      append: (_file, line) => world.logged.push(line.trimEnd()),
      displayName: (p) => path.basename(p),
      exists: (p) => Object.hasOwn(world.files, p),
      isSymlink: (p) => world.links.includes(p),
      read: (p) => world.files[p],
      attributes: (p) => ({ inode: 1, modificationDate: world.files[p].length, size: world.files[p].length }),
      deletePath: (p) => delete world.files[p],
    },
    ui: {
      alert: (message) => ({
        duration: () => ({ show: () => world.alerts.push(message) }),
      }),
    },
    userdefaults: {
      get: (key) => world.saved[key] ?? null,
      set: (key, value) => {
        world.saved[key] = value;
      },
    },
    task: { runAsync },
    timer: {
      doAfter(seconds, fn) {
        const timer = {
          seconds,
          fn,
          stop: () => {
            world.timers = world.timers.filter((other) => other !== timer);
          },
        };
        world.timers.push(timer);
        return timer;
      },
    },
    windowfilter: {
      create: () => {
        const filter = {
          rejectApp: () => filter,
          on: (event, fn) => {
            world.onWindow[event] = fn;
          },
          windows: () => world.windows,
        };
        return filter;
      },
    },
    window: { focusedWindow: () => find(world.hasFocus) },
    screen: { on },
    application: {
      frontmost: () => world.front,
      pathForBundleID: (bundle) => world.paths[bundle] ?? null,
      matchingBundleID: (bundle) => {
        const running = { ...world.running, 'com.apple.dock': world.dockPid };
        return running[bundle]
          ? {
              pid: running[bundle],
              bundleID: bundle,
              activate: () => world.activated.push(bundle),
              axElement: () => ({
                pid: running[bundle],
                children: () => (world.noList ? [] : [{ role: 'AXMenuBar' }, list]),
              }),
            }
          : null;
      },
      on,
    },
    ax: {
      on: (element, name, fn) => {
        world.watched.push({ pid: element.pid ?? world.dockPid, isList: element === list, name, fn });
      },
    },
    hostinfo: { interfaceStyle: () => world.style, on },
    power: {
      on,
      get isScreenLocked() {
        return world.locked;
      },
    },
    keycodes: {
      currentSourceID: () => world.layout,
      setSourceID: (id) => {
        world.layoutSets += 1;
        if (!world.refuseLayout) world.layout = id;
        return !world.refuseLayout;
      },
    },
    urlevent: {
      getDefaultHandler: (scheme) => world.handlers[scheme],
      setDefaultHandler: (scheme, bundle) => {
        world.handlerAsks += 1;
        world.handlers[scheme] = bundle;
        return true;
      },
    },
    httpserver: { create: httpServer },
    mouse: {
      absolutePosition: () => world.pointer,
      getCurrentScreen: () => ({ fullFrame: { x: 0, y: 0, w: 1920, h: 1080 } }),
    },
    eventtap: {
      eventTypes: TYPES,
      consume: false,
      emit: true,
      addWatcher(types, fn) {
        const tap = { types, fn, running: false };
        tap.start = () => {
          tap.running = true;
        };
        tap.stop = () => {
          tap.running = false;
        };
        world.taps.push(tap);
        return tap;
      },
    },
  };
}

// Loads `module` anew, with Chrome in front, four windows, the first of which has the
// focus. In `setup`, `stubs` puts exports in place of modules, by file name, and
// extend(hs) adds to the double of hs (hs2_ui_doubles.js).
function load(module, setup = {}) {
  for (const key of Object.keys(world)) delete world[key];
  Object.assign(world, {
    alerts: [],
    logged: [],
    focused: [],
    timers: [],
    watched: [],
    taps: [],
    onWindow: {},
    saved: {},
    selectedReads: 0,
    dockPid: 77,
    orientation: 'AXHorizontalOrientation',
    front: chrome,
    pointer: { x: 880, y: 500 },
    now: 1000,
    hasFocus: 101,
    windows: [101, 102, 103, 104].map((id) => window(id)),
    tasks: [],
    files: {},
    links: [],
    listeners: {},
    running: {},
    activated: [],
    paths: {},
    style: 'light',
    layout: 'com.apple.keylayout.Russian-Phonetic',
    layoutSets: 0,
    locked: false,
    stubs: {},
    handlers: { http: SELF, https: SELF },
    handlerAsks: 0,
    servers: [],
    ps: 'Mon Dec 21 19:20:00 2026     /System/WindowServer\n',
    ...setup,
  });
  for (const file of Object.keys(require.cache)) {
    if (file.startsWith(config)) delete require.cache[file];
  }
  globalThis.hs = stubHs();
  world.extend?.(globalThis.hs);
  for (const [file, exports] of Object.entries(world.stubs)) {
    const id = path.join(config, file);
    require.cache[id] = { id, filename: id, loaded: true, exports };
  }
  world.onActivate = (app) => tell('didActivate', app);
  Date.now = () => world.now * 1000;
  return require(path.join(config, module));
}

// Runs the timers of `seconds` waiting now.
function runTimers(seconds) {
  const due = world.timers.filter((timer) => timer.seconds === seconds);
  world.timers = world.timers.filter((timer) => timer.seconds !== seconds || timer.repeats);
  for (const timer of due) timer.fn();
}

// An event to the taps that ask for its type; `swallowed` once one of them has.
function event(type, fields = {}) {
  const one = { code: TYPES[type], flags: [], location: { x: 500, y: 400 }, ...fields };
  const taps = world.taps.filter((tap) => tap.running && tap.types.includes(one.code));
  one.swallowed = taps.some((tap) => tap.fn(one) === false);
  return one;
}

const logged = (text) => world.logged.some((line) => line.endsWith(` ${text}`));

module.exports = {
  config,
  HOME,
  SELF,
  settled,
  running,
  tell,
  on,
  event,
  world,
  load,
  app,
  chrome,
  slack,
  icon,
  window,
  focusEvents,
  runTimers,
  logged,
};
