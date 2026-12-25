// The HUD's app icons: macOS's light and dark renderings of each (as Spotlight shows
// them), which scripts/macos/app_icons.swift produces off the opening path.
//
//   const icons = create({ px, log, report, onReady });
//   icons.icon('dark', bundle)  -> a data URL; null until rendered, the bundle then queued
//   icons.fallback(bundle)      -> the app's plain icon, at once
//   icons.flush()               -> renders the queue, one run at a time, and hands what is
//                                  ready to onReady as { [key(variant, bundle)]: url }
//
// A failed run is alerted, and its bundles are asked for again at the next opening.
const { script } = require('./repo.js');
const { must } = require('./run.js');

const VARIANTS = ['light', 'dark'];
const TIMEOUT = 20;

// app_icons.swift writes the same form.
const key = (variant, bundle) => `${variant}:${bundle}`;

// What a Row or Tile of the app `bundle` names its icon by.
const refs = (appearance, bundle) =>
  bundle ? { icon: key(appearance, bundle), fallbackIcon: key('fallback', bundle) } : {};

function create({ px, log, report, onReady }) {
  const rendered = new Map(); // key -> url, null for an app with none
  const fallbacks = new Map();
  let queued = new Set();
  let running = null;

  function fallback(bundle) {
    if (!fallbacks.has(bundle)) {
      const image = HSImage.fromAppBundle(bundle, null);
      if (image) image.size = new HSSize(px, px);
      fallbacks.set(bundle, image ? image.toDataURL('png') : null);
    }
    return fallbacks.get(bundle);
  }

  async function render(bundles) {
    const startedAt = Date.now();
    const out = await must(script('macos/app_icons.swift'), [String(px), ...bundles], {
      label: 'app_icons.swift',
      timeout: TIMEOUT,
    });
    const urls = JSON.parse(out);
    for (const bundle of bundles) {
      for (const variant of VARIANTS) rendered.set(key(variant, bundle), urls[key(variant, bundle)] ?? null);
    }
    const count = Object.keys(urls).length / VARIANTS.length;
    log(`app icons: ${count} of ${bundles.length} in ${Date.now() - startedAt} ms`);
    if (count > 0) onReady(urls);
  }

  async function flush() {
    if (running || queued.size === 0) return;
    running = queued;
    queued = new Set();
    try {
      await render([...running]);
    } catch (err) {
      report(err);
    }
    running = null;
    await flush();
  }

  return {
    fallback,
    flush,
    icon(variant, bundle) {
      const url = rendered.get(key(variant, bundle));
      if (url === undefined && !running?.has(bundle)) queued.add(bundle);
      return url ?? null;
    },
  };
}

module.exports = { create, key, refs };
