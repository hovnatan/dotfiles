// The SF Symbols of the HUD's page, each drawn once as a mask that the page fills with the
// color of the text beside it: the symbol at a point size, centered in a square of `box`.
//
//   draw('symbol:', 'eye', 17, 28)  -> 'symbol:eye', its key in
//   urls                            -> { 'symbol:eye': 'data:image/png;base64,...' }
const BASE_PT = 13; // the size HSImage.fromSymbol draws at
const urls = {};

// `prefix` names the size: one symbol at two sizes needs two.
function draw(prefix, name, pt, box) {
  const image = HSImage.fromSymbol(name);
  if (!image) throw new Error(`hud_symbols: macOS has no symbol named ${name}`);
  const [w, h] = [image.size.w, image.size.h].map((side) => (side * pt) / BASE_PT);
  if (w > box || h > box) throw new Error(`hud_symbols: ${name} at ${pt} pt is larger than its ${box} pt square`);
  const canvas = hs.canvas.create({ x: 0, y: 0, w: box, h: box });
  const frame = { x: (box - w) / 2, y: (box - h) / 2, w, h };
  canvas.appendElements([{ type: 'image', image, imageScaling: 'scaleToFit', frame }]);
  urls[prefix + name] = canvas.imageFromCanvas().toDataURL('png');
  canvas.destroy(0);
  return prefix + name;
}

module.exports = { draw, urls };
