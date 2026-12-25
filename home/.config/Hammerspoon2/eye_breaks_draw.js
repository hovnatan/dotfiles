// What the eye breaks draw: the edge tab while a break is due, and the break screen while
// one is up.
//
//   const draw = require('./eye_breaks_draw.js').create(cfg, act);   act: eye_breaks.js's actions
//   draw.edgeTab({ text, due, overdueMinutes, idle })   or null, for none
//   draw.breakScreen({ remaining, long, now })          or null
const theme = require('./ui_theme.js');
const { clockText, span } = require('./eye_breaks_view.js');

const DUE_TONES = { short: 'red', long: 'purple' };
const dueTone = (due) => DUE_TONES[due];
const dueColor = (due) => theme.pillFill(dueTone(due));

// On every Space, over full-screen apps. A canvas that comes down is destroyed, never kept
// hidden: macOS leaves a hidden window on Desktop 1 alone once a full-screen Space is
// removed, and shown again it is drawn over no full-screen app (seen 2026-11-20).
const ON_TOP = ['canJoinAllSpaces', 'stationary', 'fullScreenAuxiliary'];

const fill = (fillColor, extra = {}) => ({ type: 'rectangle', action: 'fill', fillColor, ...extra });
const centered = (text, textSize, textColor, frame, extra = {}) => ({
  type: 'text',
  text,
  textSize,
  textColor,
  textAlignment: 'center',
  frame,
  ...extra,
});

// A tab on the right edge of the screen, in the color of the break a click brings:
//
//        +-----------|
//       (    +29m    |   29 minutes overdue,
//       (     3m     |   and no key or mouse for 3 of them, once that is a minute
//        +-----------|
//
// It grows with each minute the break is overdue, about its middle, from what its lines
// need to MAX_SHARE of the screen: h more every DOUBLES_IN minutes.
//   +0m  30 (45 with the idle line)    +5m  60    +20m  150    +1h  390, or the share
const TAB = theme.edgeTab;
const DOUBLES_IN = 5;
const MAX_SHARE = 1 / 3;

function tabLayout({ text, due, overdueMinutes, idle }, screen) {
  const lines = TAB.h + (idle ? TAB.idleH : 0);
  const grown = Math.floor(TAB.h * (1 + overdueMinutes / DOUBLES_IN));
  const h = Math.max(lines, Math.min(grown, Math.floor(screen.h * MAX_SHARE)));
  const top = (h - lines) / 2;
  const ink = { hex: theme.pill.text };
  return {
    frame: { x: screen.x + screen.w - TAB.w, y: screen.y + Math.floor((screen.h - h) / 2), w: TAB.w, h },
    elements: [
      // Wider than the canvas by the radius, which cuts its right corners off square.
      fill(dueColor(due), {
        roundedRectRadii: { xRadius: TAB.radius, yRadius: TAB.radius },
        frame: { x: 0, y: 0, w: TAB.w + TAB.radius, h },
      }),
      centered(text, TAB.text, ink, { x: 0, y: top + TAB.pad, w: TAB.w, h: TAB.h - TAB.pad }),
      centered(idle ?? '', TAB.idleText, ink, {
        x: 0,
        y: top + TAB.h - TAB.pad,
        w: TAB.w,
        h: TAB.idleH + TAB.pad,
      }),
    ],
  };
}

const DARK = theme.palette('dark');
const BUTTON = { w: 180, h: 40, gap: 20 };

function breakElements({ w, h }, long, shortLength) {
  const mid = h / 2;
  const line = (text, size, color, y, height) => centered(text, size, { hex: color }, { x: 0, y, w, h: height });
  const button = (id, caption, i) => {
    const x = w / 2 + (i - 1.5) * BUTTON.w + (i - 1) * BUTTON.gap;
    const y = mid + 110;
    const box = {
      id,
      trackMouseDown: true,
      action: 'strokeAndFill',
      strokeColor: { hex: DARK['shell-edge'] },
      strokeWidth: 1,
      roundedRectRadii: { xRadius: 8, yRadius: 8 },
      frame: { x, y, w: BUTTON.w, h: BUTTON.h },
    };
    const text = { x, y: y + 9, w: BUTTON.w, h: BUTTON.h - 9 };
    return [
      fill({ hex: DARK.surface }, box),
      centered(caption, 17, { hex: DARK.fg }, text, { id, trackMouseDown: true }),
    ];
  };
  const hints = [
    'Cancelled, the next break is due a whole interval on; closed, this one stays due',
    ...(long ? [`Up for ${shortLength}, it counts as a short break when cancelled or closed`] : []),
    'Locked, the break runs on, and its end is sent to the phone',
  ];
  return [
    fill({ hex: DARK['shell-bg'], alpha: 0.94 }),
    line('', 22, DARK.sub, mid - 216, 32), // CLOCK
    line('', 48, DARK.fg, mid, 64), // COUNT
    line(long ? 'Long break' : 'Look away', 64, DARK.fg, mid - 160, 84),
    line(long ? 'Get up and walk off' : 'Rest your eyes on something far off', 22, DARK.sub, mid - 60, 32),
    ...button('cancel', 'Cancel This Break', 0),
    ...button('closeBreak', 'Close (Esc)', 1),
    ...button('lock', 'Lock Screen', 2),
    ...hints.map((hint, i) => line(hint, 15, DARK.meta, mid + 170 + 26 * i, 24)),
  ];
}
const CLOCK = 1;
const COUNT = 2;

function create(cfg, act) {
  let tab = null;
  let tabShown = null; // what is drawn on it, to draw only what changed
  let screens = null; // { long, canvases, esc } while a break is up

  const newCanvas = (frame, level) => hs.canvas.create(frame).level(level).behaviorList(ON_TOP).clickActivating(false);

  function closeEdgeTab() {
    const canvas = tab;
    tab = null;
    tabShown = null;
    canvas?.destroy(0);
  }

  // On the screen with the focused window. A click takes the due break; a right click, or
  // a Control-click, snoozes it. Neither takes the focus, or reaches what is under the tab.
  function edgeTab(what) {
    const screen = what && hs.screen.main();
    if (!screen) {
      closeEdgeTab();
      return;
    }
    const { frame, elements } = tabLayout(what, screen.frame);
    const drawn = JSON.stringify([frame, elements]);
    if (drawn === tabShown) return;
    const isNew = !tab;
    if (isNew) {
      tab = newCanvas(frame, 'overlay')
        .canvasMouseEvents(true, false, false, false, true, false)
        .mouseCallback((_canvas, message) => (message === 'rightMouseDown' ? act.snooze() : act.dueBreakNow()));
    } else {
      tab.setFrame(frame);
    }
    tab.replaceElements(elements);
    if (isNew) tab.show(0);
    tabShown = drawn;
  }

  // One canvas per screen, taking its clicks; the keyboard stays with the app in front, but
  // for Esc. Whatever part of it is up, an error included, this takes down.
  //
  // The display is not kept awake under it: a long break outlasts its sleep timer, and the
  // Mac should lock with nobody at it.
  function closeBreakScreen() {
    const { canvases, esc } = screens ?? { canvases: [] };
    screens = null;
    for (const canvas of canvases) canvas.destroy(0);
    esc?.destroy();
  }

  function openBreakScreen(long) {
    screens = { long, canvases: [], esc: hs.hotkey.bind([], 'escape', act.closeBreak, null, null) };
    for (const screen of hs.screen.all()) {
      const frame = screen.fullFrame;
      const canvas = newCanvas(frame, 'screenSaver');
      screens.canvases.push(canvas);
      canvas
        .appendElements(breakElements(frame, long, span(cfg.breakLength)))
        .mouseCallback((_canvas, message, id) => {
          if (message === 'mouseDown') act[id]?.();
        })
        .show(0);
    }
  }

  // "17" for the short break, "9:32" for the long one.
  const count = ({ remaining, long }) =>
    long ? `${Math.floor(remaining / 60)}:${String(remaining % 60).padStart(2, '0')}` : String(remaining);

  function breakScreen(what) {
    if (!what || screens?.long !== what.long) closeBreakScreen();
    if (!what) return;
    if (!screens) openBreakScreen(what.long);
    for (const canvas of screens.canvases) {
      canvas.setElementAttribute(CLOCK, 'text', clockText(what.now));
      canvas.setElementAttribute(COUNT, 'text', count(what));
    }
  }

  return { edgeTab, breakScreen, isBreakScreenUp: () => screens !== null };
}

module.exports = { create, dueTone, dueColor };
