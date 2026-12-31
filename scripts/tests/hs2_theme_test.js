// Hammerspoon 2's ui_theme.js against what the panels' styles ask of it: every color they
// read is there, and what has to stand out does.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test, finish, repo } = require('./node_runner.js');

const config = path.join(repo, 'home/.config/Hammerspoon2');
const theme = require(path.join(config, 'ui_theme.js'));
const PALETTES = ['dark', 'light'].map((appearance) => [appearance, theme.palette(appearance)]);
const ACCENT = '#007aff'; // macOS's default, which selected rows are filled with

// WCAG 2's relative luminance of "#rrggbb", and the contrast ratio of two.
function luminance(hex) {
  return [0.2126, 0.7152, 0.0722].reduce((sum, weight, i) => {
    const c = Number.parseInt(hex.slice(1 + 2 * i, 3 + 2 * i), 16) / 255;
    return sum + weight * (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
  }, 0);
}
function contrast(a, b) {
  const [low, high] = [luminance(a), luminance(b)].sort((x, y) => x - y);
  return (high + 0.05) / (low + 0.05);
}
function reads(name, text, fill, atLeast) {
  const ratio = contrast(text, fill);
  assert(ratio >= atLeast, `${name} is ${ratio.toFixed(2)}:1, under ${atLeast}:1`);
}

test('every variable the pages read is a size, a color of each palette, or their own', () => {
  for (const [file, sizes, known] of [
    ['panel.css', theme.hud.sizes, 'shell-bg'],
    ['panel.css', theme.picker.sizes, 'shell-bg'],
    ['hud.css', theme.hud.sizes, 'red-bg'],
    ['picker.html', theme.picker.sizes, 'selected-fg'],
  ]) {
    const page = fs.readFileSync(path.join(config, file), 'utf8');
    const names = new Set([...page.matchAll(/var\(--([\w-]+)\)/g)].map((match) => match[1]));
    const own = new Set([...page.matchAll(/--([\w-]+):/g)].map((match) => match[1]));
    assert(names.has(known), `${file}: the scan finds the variables`);
    for (const name of names) {
      if (Object.hasOwn(sizes, name) || own.has(name)) continue;
      for (const [appearance, colors] of PALETTES) {
        assert(colors[name], `${appearance} lacks --${name}, which ${file} reads`);
      }
    }
  }
  assert.throws(() => theme.palette('bogus'));
});

test('text, Badges and toast fills read at 4.5:1 in each palette', () => {
  const fills = ['mark', 'amber', 'red', 'purple', 'green'].map((tone) => [tone, `${tone}-bg`]);
  const onShell = ['mark', 'amber', 'red', 'fg'].map((tone) => [tone, 'shell-bg']);
  const onTones = ['mark', 'amber', 'red', 'green'].map((tone) => ['fg', `${tone}-bg`]);
  for (const [appearance, colors] of PALETTES) {
    for (const [text, fill] of [...fills, ...onShell, ...onTones]) {
      reads(`${appearance}: ${text} on ${fill}`, colors[text], colors[fill], 4.5);
    }
    reads(`${appearance}: the edge on the shell`, colors['shell-edge'], colors['shell-bg'], 1.9);
    reads(`${appearance}: a selected row`, colors['selected-fg'], ACCENT, 4);
  }
});

test("the break screen's text reads on its dark cover", () => {
  const colors = theme.palette('dark');
  reads('sub', colors.sub, colors['shell-bg'], 4.5);
  reads('meta', colors.meta, colors['shell-bg'], 3);
  reads('a button', colors.fg, colors.surface, 4.5);
});

test('the pills of the menu bar and the edge tab read at 4.5:1', () => {
  for (const tone of ['muted', 'red', 'purple']) {
    const { hex, alpha } = theme.pillFill(tone);
    reads(`the ${tone} pill`, theme.pill.text, hex, 4.5);
    assert(alpha > 0 && alpha <= 1);
  }
  assert.throws(() => theme.pillFill('bogus'));
});

finish();
