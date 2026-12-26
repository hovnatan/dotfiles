// More of Hammerspoon 2 for the tests of what draws, listens and takes keys: pages,
// canvases, menu-bar items, hotkeys, sounds, microphones. Loaded over
// hs2_doubles.js, whose `world` these fill:
//
//   ui.load('hud.js', { ... })
//   world.page     { html, messages, scripts, evals, frame, shown }   the last webview
//   world.glass    what the glass helper was told
//   world.hotkeys  { 'alt+m': { pressed, released } }
const d = require('./hs2_doubles.js');
const { world } = d;

const KEYS = { cmd: 55, escape: 53, tab: 48, '`': 50, v: 9, s: 1, down: 125, up: 126 };
const SELF_PID = 1;
const SCREEN = { frame: { x: 0, y: 25, w: 1920, h: 1000 }, fullFrame: { x: 0, y: 0, w: 1920, h: 1080 } };

// An object whose every other method notes its last arguments in `set` and returns it.
const chain = (own, set = {}) =>
  new Proxy(Object.assign(own, { set }), {
    get(target, name, self) {
      if (name in target || typeof name === 'symbol') return target[name];
      return (...args) => {
        set[name] = args;
        return self;
      };
    },
  });

function webview() {
  const page = { html: null, messages: {}, scripts: [], evals: [], frame: null, shown: false };
  world.page = page;
  const view = chain({
    page,
    onMessage(name, fn) {
      page.messages[name] = fn;
      return view;
    },
    loadHTML: (html) => {
      page.html = html;
    },
    execJS: (body) => page.scripts.push(body),
    evalJSResult: (body, fn) => page.evals.push({ body, fn }),
  });
  return view;
}

function window(frame) {
  let page = null;
  const win = chain({
    webview(view) {
      page = view.page;
      page.frame = frame;
      return win;
    },
    setFrame(to) {
      page.frame = { ...page.frame, ...to };
      return win;
    },
    show() {
      page.shown = true;
      return win;
    },
  });
  return win;
}

function canvas(frame) {
  const one = chain({
    frame,
    elements: [],
    shown: false,
    destroyed: false,
    minimumTextSize: (_attrs, text) => ({ w: text.length * 8, h: 14 }),
    imageFromCanvas: () => ({ elements: one.elements, toDataURL: () => `url:${JSON.stringify(one.elements)}` }),
    setFrame(to) {
      one.frame = to;
      return one;
    },
    appendElements(elements) {
      one.elements.push(...elements);
      return one;
    },
    replaceElements(elements) {
      one.elements = elements;
      return one;
    },
    setElementAttribute(i, key, value) {
      one.elements[i][key] = value;
      return one;
    },
    mouseCallback(fn) {
      one.onMouse = fn;
      return one;
    },
    show() {
      one.shown = true;
      return one;
    },
    destroy() {
      one.destroyed = true;
    },
  });
  world.canvases.push(one);
  return one;
}

// An image as far as the modules look at one.
const image = (name) => ({ name, size: { w: 13, h: 13 }, toDataURL: () => `url:${name}` });

function extend(hs) {
  hs.appinfo.pid = SELF_PID;
  hs.application.fromPID = (pid) =>
    pid === SELF_PID ? { activate: () => world.activated.push('self') } : (world.apps[pid] ?? null);
  hs.window.focusedWindow = () => {
    const win = world.windows.find(({ id }) => id === world.hasFocus);
    return win ? { ...win, screen: SCREEN } : null;
  };
  Object.assign(hs.screen, {
    all: () => world.screens,
    main: () => world.screens[0] ?? null,
    primary: () => world.screens[0] ?? null,
  });
  hs.ui.webview = webview;
  hs.ui.window = window;
  hs.canvas = { create: canvas };
  hs.task.create = (path, _args, ended) => {
    const task = { path, ended, pid: 500, start: () => task };
    task.sendInput = (text) => world.glass.push(JSON.parse(text));
    world.helpers.push(task);
    return task;
  };
  hs.timer.doEvery = (seconds, fn) => {
    const timer = hs.timer.doAfter(seconds, fn);
    timer.repeats = true;
    return timer;
  };
  hs.keycodes.map = KEYS;
  hs.hotkey = {
    bind(mods, key, pressed, released) {
      const name = [...mods, key].join('+');
      if (world.takenKeys.includes(name)) return null;
      world.hotkeys[name] = { mods, key, pressed, released };
      return { destroy: () => delete world.hotkeys[name] };
    },
    getHotkeys: () => Object.values(world.hotkeys),
  };
  hs.menubar = {
    create(_hidden, name) {
      const item = chain({ title: null });
      world.menus[name] = item;
      return item;
    },
  };
  hs.sound = {
    named: (name) => ({ play: () => world.sounds.push(name), stop: () => {} }),
  };
  hs.hostinfo.idleTime = () => world.idle;
  hs.power.currentAssertions = () => world.assertions;
  hs.power.lockScreen = () => {
    world.lockAsks += 1;
  };
  hs.audiodevice = {
    allInputDevices: () => world.inputs,
    defaultInputDevice: () => world.inputs[world.defaultInput] ?? null,
    on: d.on,
  };
  hs.ax.elementAtPoint = (point) => world.elementAt(point);
  hs.http = {
    post: (url, body) => {
      world.posts.push({ url, body: JSON.parse(body) });
      return Promise.resolve(world.answer);
    },
  };
  hs.osascript = {
    applescript(source) {
      world.scripts.push(source);
      return Promise.resolve(world.onScript(source));
    },
  };
  hs.pasteboard = {
    types: () => world.clipboard,
    readBytes: () => world.png,
    readImage: () => ({
      saveToFile(file) {
        world.files[file] = 'png';
        return true;
      },
    }),
  };
  globalThis.HSPoint = class {
    constructor(x, y) {
      Object.assign(this, { x, y });
    }
  };
  globalThis.HSSize = class {
    constructor(w, h) {
      Object.assign(this, { w, h });
    }
  };
  globalThis.HSImage = {
    fromSymbol: image,
    fromAppBundle: (bundle) => (world.noIcon === bundle ? null : image(`plain ${bundle}`)),
  };
  // A page of the config is a file there; the rest of the files are a test's own.
  const { exists, read } = hs.fs;
  const real = (file) => file.startsWith(d.config);
  hs.fs.exists = (file) => real(file) || file.endsWith('/glass_backdrop') || exists(file);
  hs.fs.read = (file) => (real(file) ? require('node:fs').readFileSync(file, 'utf8') : read(file));
}

const load = (module, setup = {}) =>
  d.load(module, {
    extend,
    apps: {},
    screens: [SCREEN],
    glass: [],
    helpers: [],
    canvases: [],
    hotkeys: {},
    takenKeys: [],
    menus: {},
    sounds: [],
    idle: 0,
    assertions: [],
    lockAsks: 0,
    inputs: [],
    defaultInput: 0,
    elementAt: () => null,
    posts: [],
    answer: { status: 200, body: '' },
    scripts: [],
    onScript: () => ({ success: true, result: '' }),
    clipboard: [],
    png: [],
    ...setup,
  });

// A panel's page, as the module sees it.
const page = {
  loaded: () => world.page.messages.panel({ action: 'loaded' }),
  // The page has drawn the last opening, render() having returned `result`.
  answer: (result) =>
    world.page.evals
      .filter(({ body }) => body.includes('drawPanel'))
      .at(-1)
      .fn(result, null),
  opening: () => Number(world.page.evals.map(({ body }) => body.match(/drawPanel\((\d+)/)?.[1]).findLast(Boolean)),
  data() {
    const { body } = world.page.evals.findLast((one) => one.body.includes('drawPanel'));
    return JSON.parse(body.slice(body.indexOf('{'), -1));
  },
  painted: (opening = page.opening()) => world.page.messages.panel({ action: 'painted', opening }),
  // Painted, and a frame later.
  drawn(opening = page.opening()) {
    page.painted(opening);
    world.page.messages.panel({ action: 'drawn', opening });
  },
  blank: (opening = page.opening()) => world.page.messages.panel({ action: 'blank', opening }),
  blanked: (opening = page.opening()) => world.page.messages.panel({ action: 'blanked', opening }),
  // Out of the way with one pixel on the screen, which keeps the page awake.
  parked(one = world.page) {
    const { x, y } = one.frame;
    return one.shown && x === SCREEN.fullFrame.w - 1 && y === SCREEN.fullFrame.h - 1;
  },
  calls: () => world.page.evals.map(({ body }) => body).filter((body) => !body.includes('drawPanel')),
};

const key = (name, flags = [], type = 'keyDown') => d.event(type, { keyCode: KEYS[name], flags }).swallowed;

// The texts of the toasts up.
const toasts = () => world.canvases.filter((one) => one.shown && !one.destroyed).map((one) => one.elements[1].text);

module.exports = { load, page, key, toasts, SCREEN, KEYS };
