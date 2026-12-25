// Sizes and colors of what Hammerspoon draws: the HUD, the picker, toasts, menu-bar pills
// and the eye breaks. No hs calls but in appearance().

// The HUD's CSS variables, in px: 17 pt row titles over 15 pt details, as Spotlight's
// results have, and HUD_ROWS whole rows.
const HUD_ROWS = 8;
const hudSizes = {
  'font-title': 17,
  'font-heading': 17,
  'font-tile': 16,
  'font-body': 15.5,
  'font-desc': 15,
  'font-detail': 15,
  'font-tag': 13.5,
  'font-sub': 13,
  'font-micro': 12.5,
  'shell-border': 0.5,
  'shell-pad': 10,
  'tile-radius': 10,
  'rail-w': 298,
  gap: 10,
  header: 44,
  'body-pad': 6,
  tile: 54,
  row: 60,
  icon: 44,
  emblem: 11,
  'emblem-gap': 3,
  'font-emblem': 9,
  'tile-icon': 28,
  'row-status': 24,
  'tag-max-w': 188,
  'sc-keys-w': 160,
};
// The shape macOS draws an app icon in: 100/1024 in from each edge of its canvas, with
// corners of 185/1024 (measured on app_icons.swift's output, macOS 27.2). It cuts the
// ends of an Emblem's band.
hudSizes['icon-inset'] = (hudSizes.icon * 100) / 1024;
hudSizes['icon-corner'] = (hudSizes.icon * 185) / 1024;
hudSizes['pane-h'] = hudSizes.header + 2 * hudSizes['body-pad'] + HUD_ROWS * hudSizes.row;
// Concentric with the Tile in its corner: the Tile's radius plus its inset.
hudSizes['shell-radius'] = hudSizes['tile-radius'] + hudSizes['shell-pad'] + hudSizes['shell-border'];

const hud = {
  paneW: 540,
  // A Tile's SF Symbol and a Row's trailing one, in points, inside tile-icon and row-status.
  symbolPt: 17,
  statusSymbolPt: 15,
  sizes: hudSizes,
};

const pickerSizes = { pad: 6, row: 56, 'row-radius': 8, title: 15.5, detail: 13 };
pickerSizes['shell-radius'] = pickerSizes['row-radius'] + pickerSizes.pad;
const picker = { sizes: pickerSizes };

const toast = { textSize: 16, padding: 14, radius: 12, strokeWidth: 2 };

const edgeTab = { w: 76, h: 30, pad: 6, radius: 8, text: 14.5, idleText: 12, idleH: 15 };

// The CSS custom properties of hud.css and picker.html, whose text is in the system's
// label colors and not from here, and the toasts' tones. surface, sub and meta are the
// break screen's, which is dark in either appearance.
const PALETTES = {
  dark: {
    'shell-bg': '#222224',
    'shell-edge': '#626266',
    surface: '#3e3e40',
    'selected-fg': '#ffffff',
    border: '#444447',
    mark: '#85caff',
    'mark-bg': '#1c3550',
    amber: '#f2b963',
    fg: '#ffffff',
    sub: '#c4c4c9',
    meta: '#777777',
    green: '#4cd964',
    'green-bg': '#1b3822',
    red: '#ff6961',
    'red-bg': '#471f1e',
    purple: '#d48cff',
    'purple-bg': '#392245',
    'amber-bg': '#3c2e19',
  },
  light: {
    'shell-bg': '#efefef',
    'shell-edge': '#aeaeae',
    'selected-fg': '#ffffff',
    border: '#dcdcdc',
    mark: '#0062cc',
    'mark-bg': '#e2eeff',
    amber: '#8f4f00',
    fg: '#333333',
    green: '#1f7a34',
    'green-bg': '#dff6e5',
    red: '#c42b23',
    'red-bg': '#fde5e4',
    purple: '#6639b7',
    'purple-bg': '#ebe6fc',
    'amber-bg': '#fcead2',
  },
};

// Menu-bar pills and the Edge tab: white text over a solid tone that reads on a light
// and a dark menu bar.
const pill = {
  text: PALETTES.dark.fg,
  alpha: 0.92,
  fills: { muted: '#636366', red: '#c43129', purple: '#7e3b9e' },
};

function known(table, name, what) {
  if (!Object.hasOwn(table, name)) throw new Error(`ui_theme: unknown ${what}: ${name}`);
  return table[name];
}

const pillFill = (tone) => ({ hex: known(pill.fills, tone, 'pill tone'), alpha: pill.alpha });
const palette = (appearance) => known(PALETTES, appearance, 'appearance');
const appearance = () => hs.hostinfo.interfaceStyle();

// Black or white, whichever stands out more on the color `hex` ("#rrggbb").
function inkOn(hex) {
  if (typeof hex !== 'string' || !/^#[0-9a-f]{6}$/i.test(hex)) {
    throw new Error(`ui_theme: not a color written #rrggbb: ${hex}`);
  }
  const [r, g, b] = [1, 3, 5].map((at) => {
    const c = Number.parseInt(hex.slice(at, at + 2), 16) / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  // 0.179: where a color's contrast with black equals its contrast with white.
  return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.179 ? '#000000' : '#ffffff';
}

module.exports = { hud, picker, toast, edgeTab, pill, pillFill, palette, appearance, inkOn };
