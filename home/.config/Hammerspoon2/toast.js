// Toasts (GLOSSARY.md): a short message in the middle of the focused screen, in ui_theme.js's
// colors and sizes. Each new one goes under those still up.
//
//   const up = toast.show('Mic live', { tone: 'red', seconds: 0.8 });
//   up.close();
const theme = require('./ui_theme.js');

// A tone colors the fill and the border, so that "Mic live" and "Mic muted" differ in the
// corner of the eye; the text stays the palette's own.
const TONES = {
  edge: ['shell-bg', 'shell-edge'],
  accent: ['mark-bg', 'mark'],
  amber: ['amber-bg', 'amber'],
  red: ['red-bg', 'red'],
  green: ['green-bg', 'green'],
};
const FADE_OUT = 0.12;
const GAP = 8;
const MAX_WIDTH = 0.8; // of the screen

let up = [];

function show(text, { tone = 'edge', seconds = 2, fadeIn = 0.08 } = {}) {
  if (!TONES[tone]) throw new Error(`toast: unknown tone: ${tone}`);
  const screen = hs.screen.main();
  // No screen at all: the lid is shut, or the displays sleep.
  if (!screen) return { close() {} };
  const { textSize, padding, radius, strokeWidth } = theme.toast;
  const palette = theme.palette(theme.appearance());
  const [fill, stroke] = TONES[tone].map((name) => palette[name]);
  const bounds = screen.fullFrame;

  const canvas = hs.canvas.create({ x: 0, y: 0, w: 1, h: 1 });
  const size = canvas.minimumTextSize({ textSize }, text);
  const w = Math.min(Math.ceil(size.w) + 2 * padding, Math.floor(bounds.w * MAX_WIDTH));
  const lines = Math.ceil((size.w + 2 * padding) / w);
  const h = Math.ceil(size.h * lines) + 2 * padding;
  const top = Math.max(bounds.y + Math.floor((bounds.h - h) / 2), ...up.map((one) => one.bottom + GAP));
  canvas.setFrame({ x: bounds.x + Math.floor((bounds.w - w) / 2), y: top, w, h });
  canvas.appendElements([
    {
      type: 'rectangle',
      action: 'strokeAndFill',
      fillColor: { hex: fill },
      strokeColor: { hex: stroke },
      strokeWidth,
      roundedRectRadii: { xRadius: radius, yRadius: radius },
      frame: { x: strokeWidth / 2, y: strokeWidth / 2, w: w - strokeWidth, h: h - strokeWidth },
    },
    {
      type: 'text',
      text,
      textSize,
      textColor: { hex: palette.fg },
      textAlignment: 'center',
      frame: { x: padding, y: padding, w: w - 2 * padding, h: h - 2 * padding },
    },
  ]);
  canvas.level('screenSaver').behaviorList(['canJoinAllSpaces', 'stationary', 'fullScreenAuxiliary']);
  canvas.clickActivating(false).ignoreMouseEvents(true).show(fadeIn);

  const one = {
    bottom: top + h,
    close() {
      if (!up.includes(one)) return;
      up = up.filter((other) => other !== one);
      timer.stop();
      canvas.destroy(FADE_OUT);
    },
  };
  up.push(one);
  const timer = hs.timer.doAfter(seconds, one.close);
  return one;
}

module.exports = { show };
