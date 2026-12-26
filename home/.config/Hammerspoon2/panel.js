// A panel of our own page that holds the keyboard while up: what the picker and the HUD
// have in common. The caller brings the page, what its messages mean and where the panel
// goes:
//
//   const view = panel.create({ name: 'picker', page: 'picker.html', radius: 14, log, failure,
//                               handlers: { pick: (message) => ... },
//                               onSeen, onDismiss, onClose });
//   view.show(data, frame, check);      check(what render() returned) -> a detail for the log
//
//   show --the window in its place, still blank; render(data)--> page --result--> check()
//   page --rendered, in its next animation frame: "painted"--> the glass seen with it
//        --a frame later: "drawn"--> Hammerspoon activated, for the keyboard; onSeen(), for
//             what would hold up the opening
//        none within DRAW seconds --> closed, the keyboard given back, alerted
//   page --any other action--> handlers[action](message)
//   the keyboard lost (a click elsewhere, Cmd-Tab) --> closed, onDismiss(); nothing
//        activated, the user went somewhere
//   another panel opened --> closed, onDismiss(); that one gives the keyboard back to the
//        app this one was over
//   a reload with it up --> the keyboard given back
//   closed, by any of these or by the caller --> onClose(); the page blank, the glass goes
//        with it, not before: giving the keyboard back holds the page up for some frames
//
// Hammerspoon is the active app once a panel is seen. A pick does not activate the app
// before (pick(), below): what was picked comes forward, and an activation first would
// land on the window that was in front, for as long as the switch takes.
//
// The page is loaded once and kept: a first load starts a WebKit process. Nor is its window
// ever hidden, for WebKit puts the page of a hidden one to sleep, and waking it was most of
// what an opening took (first frame 21 to 63 ms after the call, 4 to 8 in a window that was
// up; 2026-12-25). Closed, the page is blanked and the window parked with one pixel on the
// screen: with none it counts as hidden. A blank window still takes the clicks on it, so
// that pixel is in a corner where there is nothing to click.
//
// The window moves before the page draws, as WebKit draws only what is on the screen: moved
// after, the glass was up empty for 33 to 67 ms. Activating Hammerspoon blocks for 10 to
// 50 ms, and the page's frames with it, so that comes last (2026-12-25).
//
// Page and glass are two processes, a frame apart at times, and rows with no glass behind
// them are what the eye catches. The glass answers a message a frame sooner than WebKit
// shows a change made with it (recorded 2026-12-25), so "painted" goes with the change and
// "blank" a frame after it: the glass is never the later to come or the first to go.
//
// One panel is up at a time: there is one glass, and one keyboard to give back.
const glass = require('./glass.js');

const DRAW = 1; // seconds the page has to say it has drawn
const BLANK = 0.3; // seconds the page has to say it is blank
const DIR = hs.appinfo.configDir;
// Kept: looking it up took 7 to 15 ms of an opening.
const self = hs.application.fromPID(hs.appinfo.pid);
if (!self) throw new Error('macOS does not list Hammerspoon 2 among the running apps');

// Run in every page, before its own scripts.
const PAGE_SCRIPT = `
document.addEventListener('contextmenu', (e) => e.preventDefault(), true);
const tellPanel = (message) => window.webkit.messageHandlers.panel.postMessage(message);
window.addEventListener('blur', () => tellPanel({ action: 'blur' }));
window.addEventListener('load', () => tellPanel({ action: 'loaded' }));
let closing = false;
function drawPanel(opening, w, h, data) {
  closing = false;
  // The page hears of its window's new size only later, and render() scrolls by it.
  Object.assign(document.documentElement.style, { width: w + 'px', height: h + 'px' });
  const result = render(data);
  document.body.style.opacity = 1;
  requestAnimationFrame(() => {
    tellPanel({ action: 'painted', opening });
    requestAnimationFrame(() => tellPanel({ action: 'drawn', opening }));
  });
  return result;
}
function blankPanel(opening) {
  closing = true;
  requestAnimationFrame(() => {
    if (!closing) return;
    document.body.style.opacity = 0;
    requestAnimationFrame(() => {
      tellPanel({ action: 'blank', opening });
      requestAnimationFrame(() => tellPanel({ action: 'blanked', opening }));
    });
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

// The bottom right corner of the screen furthest right, and of those the lowest: a window
// begun there reaches onto no other screen.
function outerCorner() {
  const corners = hs.screen.all().map(({ fullFrame: { x, y, w, h } }) => ({ x: x + w, y: y + h }));
  return corners.sort((a, b) => b.x - a.x || b.y - a.y)[0];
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

function create({
  name,
  page,
  radius,
  log,
  failure,
  handlers,
  onSeen = () => {},
  onDismiss = () => {},
  onClose = () => {},
}) {
  const { fail, guarded } = failure;
  let loaded = false;
  let opening = 0; // which one this is: a message from an earlier one is told apart by it
  let askedAt = 0;
  let timer = null; // for the page to say it has drawn, or once closed that it is blank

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
    .behaviorList(['canJoinAllSpaces', 'fullScreenAuxiliary', 'stationary', 'ignoresCycle'])
    .acceptFirstClick(true)
    .webview(view);

  const isOpen = () => up === dismiss;

  function stopTimer() {
    timer?.stop();
    timer = null;
  }

  function park() {
    const corner = outerCorner();
    // No display: the next one parks it.
    if (!corner) return;
    window
      .allowKeyboardFocus(false)
      .setFrame({ x: corner.x - 1, y: corner.y - 1 })
      .show();
  }

  function afterBlank() {
    stopTimer();
    if (!up) glass.hide();
    park();
  }

  // With `giveBack` the app before is activated again, so its window has the keyboard;
  // without, something else has to take it. Returns that app.
  function hide(why, giveBack) {
    const before = previous;
    up = null;
    previous = null;
    stopTimer();
    view.execJS(`blankPanel(${opening})`);
    timer = hs.timer.doAfter(BLANK, () => guarded(afterBlank));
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
      glass.show();
      log(`painted: opening ${opening}, in ${Date.now() - askedAt} ms`);
    } else if (action === 'drawn' && isOpen()) {
      stopTimer();
      window.show();
      self.activate(true);
      onSeen();
    } else if (action === 'blank' && !up) {
      glass.hide();
    } else if (action === 'blanked' && !isOpen()) {
      afterBlank();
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

  park();
  hs.screen.on('change', () => {
    if (!isOpen()) guarded(park);
  });

  return {
    isOpen,

    show(data, at, check) {
      if (!loaded) fail('its page is still loading (Hammerspoon has just reloaded?): try again in a moment');
      askedAt = Date.now();
      stopTimer();
      opening += 1;
      const current = opening;
      const front = hs.application.frontmost();
      const before = front && front.pid !== hs.appinfo.pid ? front : previous;
      if (up && !isOpen()) up(`the ${name} panel opens`);
      previous = before;
      up = dismiss;
      glass.place(at, radius);
      window.allowKeyboardFocus(true).setFrame(at);
      evaluate(`return drawPanel(${current}, ${at.w}, ${at.h}, ${JSON.stringify(data)})`, (result) => {
        if (current !== opening) return;
        const place = `${at.w}x${at.h} at (${at.x}, ${at.y})`;
        log(`shown: ${check(result)}, ${place}; in front before: ${previous?.bundleID ?? 'none'}`);
      });
      timer = hs.timer.doAfter(DRAW, () => guarded(neverDrawn));

      function neverDrawn() {
        hide('never drawn', true);
        onDismiss();
        fail(`the page did not draw within ${DRAW} s, so closed`);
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
