// Unit tests for chrome_extensions/new_tabs/open_links_in_new_tab.js and its
// manifest.json wiring. Runs under Node from chrome_new_tabs_extension_test.sh.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { finish, repo, test } from './node_runner.js';

const require = createRequire(import.meta.url);
const { findAnchor, shouldForceNewTab, installOpenLinksInNewTab } = require(
  path.join(repo, 'chrome_extensions/new_tabs/open_links_in_new_tab.js'),
);

function makeEl(tag, attrs = {}, extra = {}) {
  const map = new Map(Object.entries(attrs));
  const nsMap = new Map(Object.entries(extra.nsAttrs || {}));
  return {
    nodeType: 1,
    localName: tag,
    isContentEditable: Boolean(extra.isContentEditable),
    baseURI: extra.baseURI ?? 'https://example.com/list',
    hasAttribute: (name) => map.has(name),
    getAttribute: (name) => (map.has(name) ? map.get(name) : null),
    setAttribute: (name, value) => map.set(name, String(value)),
    removeAttribute: (name) => map.delete(name),
    getAttributeNS: (ns, name) => {
      const key = `${ns}|${name}`;
      return nsMap.has(key) ? nsMap.get(key) : null;
    },
  };
}

function makeClickEvent(pathNodes, overrides = {}) {
  let stopped = false;
  let prevented = false;
  return {
    isTrusted: true,
    defaultPrevented: false,
    button: 0,
    metaKey: false,
    ctrlKey: false,
    shiftKey: false,
    altKey: false,
    composedPath: () => pathNodes,
    stopImmediatePropagation: () => {
      stopped = true;
    },
    preventDefault: () => {
      prevented = true;
    },
    get wasStopped() {
      return stopped;
    },
    get wasPrevented() {
      return prevented;
    },
    ...overrides,
  };
}

function makeFakeWindow(href) {
  const listeners = [];
  const timers = [];
  return {
    location: { href },
    addEventListener: (type, fn, opts) => listeners.push({ type, fn, opts }),
    setTimeout: (fn, ms) => {
      timers.push({ fn, ms });
      return timers.length;
    },
    dispatchClick: (event) => {
      for (const l of listeners) {
        if (l.type === 'click') l.fn(event);
      }
    },
    flushTimers: () => {
      while (timers.length > 0) {
        timers.shift().fn();
      }
    },
    listeners,
    timers,
  };
}

test('manifest wires open_links_in_new_tab.js for http and https at document_start', () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(repo, 'chrome_extensions/new_tabs/manifest.json'), 'utf8'));
  const entry = manifest.content_scripts.find((c) => c.js.includes('open_links_in_new_tab.js'));
  assert(entry, 'manifest must register open_links_in_new_tab.js');
  assert.deepEqual(entry.matches, ['http://*/*', 'https://*/*']);
  assert.equal(entry.run_at, 'document_start');
  assert.equal(entry.all_frames, true);
});

test('forces _blank on http(s) links, stops SPA routers, and restores target', () => {
  const win = makeFakeWindow('https://example.com/list');
  installOpenLinksInNewTab(win);
  assert.equal(win.listeners.length, 1);
  assert.equal(win.listeners[0].opts?.capture, true);

  const span = makeEl('span');
  const anchor = makeEl('a', { href: '/items/42' });
  const event = makeClickEvent([span, anchor]);
  win.dispatchClick(event);

  assert.equal(anchor.getAttribute('target'), '_blank');
  assert.equal(event.wasStopped, true);
  assert.equal(event.wasPrevented, false);
  assert.equal(win.timers.length, 1);
  assert.equal(win.timers[0].ms, 0);

  win.flushTimers();
  assert.equal(anchor.hasAttribute('target'), false);

  // Restores a pre-existing non-_blank target after the click.
  const selfAnchor = makeEl('a', { href: 'http://other.test/page', target: '_self' });
  const selfEvent = makeClickEvent([selfAnchor]);
  win.dispatchClick(selfEvent);
  assert.equal(selfAnchor.getAttribute('target'), '_blank');
  assert.equal(selfEvent.wasStopped, true);
  win.flushTimers();
  assert.equal(selfAnchor.getAttribute('target'), '_self');

  // Already-_blank links are left untouched so page handlers (e.g. menu close) still run.
  const blankAnchor = makeEl('a', { href: 'https://other.test', target: '_blank' });
  const blankEvent = makeClickEvent([blankAnchor]);
  win.dispatchClick(blankEvent);
  assert.equal(blankEvent.wasStopped, false);
  assert.equal(win.timers.length, 0);
});

test('resolves an href against the element base, and handles area elements and SVG xlink:href', () => {
  const page = 'https://docs.example.com/v1/index.html';
  // Against the page this would be a same-document anchor.
  assert.equal(
    shouldForceNewTab(makeEl('a', { href: 'index.html#top' }, { baseURI: 'https://docs.example.com/v2/' }), page),
    true,
  );
  assert.equal(shouldForceNewTab(makeEl('area', { href: 'https://example.com/map' }), page), true);
  const svgLink = makeEl('a', {}, { nsAttrs: { 'http://www.w3.org/1999/xlink|href': 'https://example.com/svg' } });
  assert.equal(shouldForceNewTab(svgLink, page), true);
  assert.equal(shouldForceNewTab(makeEl('a', { href: '/ok', 'data-turbo-method': 'get' }), page), true);
});

test('skips hash anchors, non-http schemes, downloads, non-GET, modifiers, editors, and nested buttons', () => {
  const page = 'https://mail.google.com/mail/u/0/#inbox';
  for (const anchor of [
    makeEl('a', {}),
    makeEl('a', { href: '' }),
    makeEl('a', { href: '   ' }),
    makeEl('a', { href: '#section' }),
    makeEl('a', { href: 'https://mail.google.com/mail/u/0/#sent' }),
    makeEl('a', { href: 'javascript:void(0)' }),
    makeEl('a', { href: 'mailto:a@example.com' }),
    makeEl('a', { href: 'tel:+123456' }),
    makeEl('a', { href: 'slack://open' }),
    makeEl('a', { href: 'http://[::1' }),
    makeEl('a', { href: 'https://example.com/file.zip', download: '' }),
    makeEl('a', { href: 'https://example.com/item/1', 'data-turbo-method': 'delete' }),
    makeEl('a', { href: 'https://example.com/logout', 'data-method': 'post' }),
  ]) {
    assert.equal(shouldForceNewTab(anchor, page), false);
  }

  // Different path with hash still opens in a new tab.
  assert.equal(shouldForceNewTab(makeEl('a', { href: 'https://mail.google.com/mail/u/1/#inbox' }), page), true);

  const link = makeEl('a', { href: 'https://example.com' });
  assert.equal(findAnchor(makeClickEvent([link], { isTrusted: false })), null);
  assert.equal(findAnchor(makeClickEvent([link], { defaultPrevented: true })), null);
  assert.equal(findAnchor(makeClickEvent([link], { button: 1 })), null);
  assert.equal(findAnchor(makeClickEvent([link], { metaKey: true })), null);
  assert.equal(findAnchor(makeClickEvent([link], { ctrlKey: true })), null);
  assert.equal(findAnchor(makeClickEvent([link], { shiftKey: true })), null);
  assert.equal(findAnchor(makeClickEvent([link], { altKey: true })), null);
  assert.equal(findAnchor(makeClickEvent([makeEl('button'), link])), null);
  assert.equal(findAnchor(makeClickEvent([makeEl('span', {}, { isContentEditable: true }), link])), null);
  assert.equal(
    findAnchor(makeClickEvent([makeEl('a', { href: 'https://example.com' }, { isContentEditable: true })])),
    null,
  );
});

finish();
