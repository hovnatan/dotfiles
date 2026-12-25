// A menu-bar item that shows its title plain or on a colored pill. The pill is an image: a
// title has no background of its own.
//
//   const item = create('mic_mute');
//   item.show('MUTE', theme.pillFill('muted'));   drawn only where it changes something
//   item.show('Mic');
//   item.menu                                     the hs.menubar item
const theme = require('./ui_theme.js');

const HEIGHT = 18;
const PAD = 6;
const RADIUS = 5;
const TEXT_SIZE = 13; // the menu bar's own

function render(title, fillColor) {
  const canvas = hs.canvas.create({ x: 0, y: 0, w: 1, h: HEIGHT });
  const size = canvas.minimumTextSize({ textSize: TEXT_SIZE }, title);
  const w = Math.ceil(size.w) + 2 * PAD;
  canvas.setFrame({ x: 0, y: 0, w, h: HEIGHT });
  canvas.appendElements([
    { type: 'rectangle', action: 'fill', fillColor, roundedRectRadii: { xRadius: RADIUS, yRadius: RADIUS } },
    {
      type: 'text',
      text: title,
      textSize: TEXT_SIZE,
      textColor: { hex: theme.pill.text },
      textAlignment: 'center',
      frame: { x: 0, y: (HEIGHT - size.h) / 2, w, h: size.h },
    },
  ]);
  const image = canvas.imageFromCanvas();
  canvas.destroy(0);
  if (!image) throw new Error(`menubar_pill: could not draw "${title}"`);
  // The menu bar would draw a template in one color.
  image.template = false;
  return image;
}

function create(name) {
  const menu = hs.menubar.create(false, name);
  let shown = null;
  return {
    menu,
    show(title, fill = null) {
      const face = JSON.stringify([title, fill]);
      if (face === shown) return;
      menu.setIcon(fill && render(title, fill));
      menu.title = fill ? null : title;
      shown = face;
    },
  };
}

module.exports = { create };
