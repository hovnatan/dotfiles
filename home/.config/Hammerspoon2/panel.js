// A panel of our own page that holds the keyboard while up: what the picker and the HUD
// have in common. The caller brings the page, what its messages mean and where the panel
// goes:
//
//   const view = panel.create({ name: 'picker', page: 'picker.html', radius: 14, log, failure,
//                               handlers: { pick: (message) => ... }, onDismiss, onClose });
//   view.show(data, frame, check);      check(what render() returned) -> a detail for the log
//
//   show --the window up, its page and glass not seen; render(data)--> page --result--> check()
//   page --drawn, two animation frames on: seen, and "painted"--> the glass seen with it
//        none within REVEAL seconds --> closed, the keyboard given back, alerted
//   page --any other action--> handlers[action](message)
//   the keyboard lost (a click elsewhere, Cmd-Tab) --> closed, onDismiss(); nothing
//        activated, the user went somewhere
//   another panel opened --> closed, onDismiss(); that one gives the keyboard back to the
//        app this one was over
//   a reload with it up --> the keyboard given back
//   closed, by any of these or by the caller --> onClose(); the page blank, the glass goes
//        with it, not before: giving the keyboard back holds the page up for some frames
//
// Hammerspoon is the active app while a panel is up. A pick does not activate the app
// before (pick(), below): what was picked comes forward, and an activation first would
// land on the window that was in front, for as long as the switch takes.
//
// The page is loaded once and kept: a first load starts a WebKit process. A hidden page
// does not paint, so the next opening would flash the last one's rows: the page is blanked
// before its window is hidden, and seen again once the new rows are drawn. A window here
// has no transparency of its own to do this with.
//
// Page and glass are two processes, a frame apart at times, and rows with no glass behind
// them are what the eye catches. The glass answers a message a frame sooner than WebKit
// shows a change made with it (recorded 2026-12-25), so "painted" goes with the change and
// "blank" a frame after it: the glass is never the later to come or the first to go.
//
// One panel is up at a time: there is one glass, and one keyboard to give back.
const glass = require('./glass.js');

const REVEAL = 1; // seconds; ten times what a page takes (73 to 133 ms, 2026-12-25)
const HIDE = 0.3; // seconds the page has to say it is blank
const DIR = hs.appinfo.configDir;
const self = () => hs.application.fromPID(hs.appinfo.pid);

// Run in every page, before its own scripts.
const PAGE_SCRIPT = `
document.addEventListener('contextmenu', (e) => e.preventDefault(), true);
const tellPanel = (message) => window.webkit.messageHandlers.panel.postMessage(message);
const onceDrawn = (fn) => requestAnimationFrame(() => requestAnimationFrame(fn));
window.addEventListener('blur', () => tellPanel({ action: 'blur' }));
window.addEventListener('load', () => tellPanel({ action: 'loaded' }));
let lastOpening = 0;
function drawPanel(opening, w, h, data) {
  lastOpening = opening;
  // The page hears of its window's new size only later, and render() scrolls by it.
  Object.assign(document.documentElement.style, { width: w + 'px', height: h + 'px' });
  const result = render(data);
  onceDrawn(() => {
    if (opening !== lastOpening) return;
    document.body.style.opacity = 1;
    tellPanel({ action: 'painted', opening });
  });
  return result;
}
function blankPanel(opening) {
  lastOpening = 0;
  requestAnimationFrame(() => {
    if (lastOpening !== 0) return;
    document.body.style.opacity = 0;
    requestAnimationFrame(() => tellPanel({ action: 'blank', opening }));
    onceDrawn(() => tellPanel({ action: 'blanked', opening }));
  });
}`;

let up = null; // the panel that is up, by its dismiss(why)
let previous = null; // the app in front before it

// The app the user has in front: with a panel up that is Hammerspoon to macOS, and the app
// the panel is over to the user.
const appInFront = () => previous ?? hs.application.frontmost();

// The page's blur does not always come when another app is clicked.
hs.application.on('didActivate', (app) => {
  if (app.pid !== hs.appinfo.pid) up?.(`${app.bundleID} came forward`);
});
require('./shutdown.js').add(() => previous?.activate(false));

const contains = ({ x, y, w, h }, point) => point.x >= x && point.x < x + w && point.y >= y && point.y < y + h;
const screenAt = (point) => hs.screen.all().find((screen) => contains(screen.fullFrame, point)) ?? null;

// The screen a panel opened by key goes on: the focused window's, else the pointer's.
function focusedScreen() {
  const screen = hs.window.focusedWindow()?.screen ?? screenAt(hs.mouse.absolutePosition()) ?? hs.screen.primary();
  if (!screen) throw new Error('no screen to show a panel on');
  return screen;
}

const centered = ({ x, y, w, h }, width, height) => ({
  x: x + Math.floor((w - width) / 2),
  y: y + Math.floor((h - height) / 2),
  w: width,
  h: height,
});

// The page with the files its tags name put in their place: a page handed over as a
// string has no folder to load from.
function pageOf(name) {
  const read = (file) => {
    const text = hs.fs.exists(`${DIR}/${file}`) && hs.fs.read(`${DIR}/${file}`);
    if (!text) throw new Error(`cannot read ${DIR}/${file}`);
    return text;
  };
  const html = read(name)
    .replace(/<link rel="stylesheet" href="([\w.-]+)" \/>/g, (_tag, file) => `<style>\n${read(file)}</style>`)
    .replace(/<script src="([\w.-]+)"><\/script>/g, (_tag, file) => `<script>\n${read(file)}</script>`)
    .replace('<head>', () => `<head>\n<script>${PAGE_SCRIPT}</script>`);
  const stray = html.match(/<link[^>]*>|<script[^>]*src=[^>]*>/)?.[0];
  if (stray) throw new Error(`${name} has ${stray}, which a panel cannot load`);
  return html;
}

function create({ name, page, radius, log, failure, handlers, onDismiss = () => {}, onClose = () => {} }) {
  const { fail, guarded } = failure;
  let loaded = false;
  let opening = 0; // which one this is: a message from an earlier one is told apart by it
  let revealTimer = null;
  let hideTimer = null;

  const view = hs.ui
    .webview()
    .contentBackground(false)
    .onMessage(name, (message) => guarded(received, message))
    .onMessage('panel', (message) => guarded(lifecycle, message));
  view.loadHTML(pageOf(page));
  const window = hs.ui
    .window({ x: 0, y: 0, w: 1, h: 1 })
    .titled(false)
    .backgroundColor('clear')
    .level('popUpMenu')
    .behaviorList(['moveToActiveSpace', 'fullScreenAuxiliary'])
    .allowKeyboardFocus(true)
    .acceptFirstClick(true)
    .webview(view);

  const isOpen = () => up === dismiss;

  function stopTimers() {
    revealTimer?.stop();
    hideTimer?.stop();
    revealTimer = null;
    hideTimer = null;
  }

  function hideWindow() {
    hideTimer?.stop();
    hideTimer = null;
    if (!up) glass.hide();
    window.hide();
  }

  // With `giveBack` the app before is activated again, so its window has the keyboard;
  // without, something else has to take it. Returns that app.
  function hide(why, giveBack) {
    const before = previous;
    up = null;
    previous = null;
    stopTimers();
    view.execJS(`blankPanel(${opening})`);
    hideTimer = hs.timer.doAfter(HIDE, hideWindow);
    if (giveBack) before?.activate(false);
    log(`closed: ${why}${giveBack && before ? `, back to ${before.bundleID}` : ''}`);
    onClose();
    return before;
  }

  const dismiss = (why) =>
    guarded(() => {
      hide(why, false);
      onDismiss();
    });

  function lifecycle({ action, opening: which }) {
    if (action === 'loaded') {
      loaded = true;
      log('page loaded');
    } else if (action === 'blur') {
      if (isOpen()) dismiss('lost the keyboard');
    } else if (which !== opening) {
      log(`${action} opening ${which}, now at ${opening}: dropped`);
    } else if (action === 'painted' && isOpen()) {
      revealTimer?.stop();
      revealTimer = null;
      glass.show();
      log(`painted: opening ${opening}`);
    } else if (action === 'blank' && !up) {
      glass.hide();
    } else if (action === 'blanked' && !isOpen()) {
      hideWindow();
    }
  }

  function received(message) {
    const handler = handlers[message?.action];
    if (!handler) fail(`the page sent a message not known here: ${JSON.stringify(message)}`);
    // A click as the keyboard went: the closing has answered already.
    if (isOpen()) handler(message);
    else log(`${message.action} after closing: dropped`);
  }

  // Runs `body` in the page; `then` gets what it returns.
  function evaluate(body, then = () => {}) {
    view.evalJSResult(body, (result, error) =>
      guarded(() => {
        if (error) fail(`the page failed to run ${body.slice(0, 40)}: ${error}`);
        then(result);
      }),
    );
  }

  return {
    isOpen,

    show(data, at, check) {
      if (!loaded) fail('its page is still loading (Hammerspoon has just reloaded?): try again in a moment');
      stopTimers();
      opening += 1;
      const current = opening;
      const front = hs.application.frontmost();
      const before = front && front.pid !== hs.appinfo.pid ? front : previous;
      if (up && !isOpen()) up(`the ${name} panel opens`);
      previous = before;
      up = dismiss;
      glass.place(at, radius);
      window.setFrame(at).show();
      self().activate(true);
      revealTimer = hs.timer.doAfter(REVEAL, () => guarded(neverPainted));
      evaluate(`return drawPanel(${current}, ${at.w}, ${at.h}, ${JSON.stringify(data)})`, (result) => {
        if (current !== opening) return;
        const place = `${at.w}x${at.h} at (${at.x}, ${at.y})`;
        log(`shown: ${check(result)}, ${place}; in front before: ${previous?.bundleID ?? 'none'}`);
      });

      function neverPainted() {
        hide('never painted', true);
        onDismiss();
        fail(`the page did not paint within ${REVEAL} s: nothing to see, so closed`);
      }
    },

    // Closes and gives the keyboard back to the app before: Esc leaves things as they were.
    close(why) {
      if (isOpen()) hide(why, true);
    },

    // Closes for a pick and runs `fn`, which brings forward what was picked; if it throws,
    // nothing came forward and the keyboard goes back. Returns whether it came forward.
    pick(why, fn, ...args) {
      const before = hide(why, false);
      const picked = guarded(fn, ...args);
      if (!picked) before?.activate(false);
      return picked;
    },

    // Calls the page's function `fn` with `args`, which reach it as data.
    call: (fn, ...args) => evaluate(`${fn}(...${JSON.stringify(args)})`),
  };
}

module.exports = { create, appInFront, focusedScreen, centered };
