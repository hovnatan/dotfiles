const INTERACTIVE_TAGS = new Set(['button', 'input', 'select', 'textarea', 'summary']);
const XLINK_NS = 'http://www.w3.org/1999/xlink';

function findAnchor(event) {
  if (!event.isTrusted || event.defaultPrevented || event.button !== 0) {
    return null;
  }
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) {
    return null;
  }
  for (const node of event.composedPath()) {
    if (node.nodeType !== 1) {
      continue;
    }
    if (node.isContentEditable || INTERACTIVE_TAGS.has(node.localName)) {
      return null;
    }
    if (node.localName === 'a' || node.localName === 'area') {
      return node;
    }
  }
  return null;
}

function shouldForceNewTab(anchor, pageHref) {
  if (anchor.hasAttribute('download')) {
    return false;
  }
  const method = anchor.getAttribute('data-turbo-method') ?? anchor.getAttribute('data-method');
  if (method && method.trim().toLowerCase() !== 'get') {
    return false;
  }
  const target = anchor.getAttribute('target');
  if (target && target.trim().toLowerCase() === '_blank') {
    return false;
  }
  const rawHref = anchor.getAttribute('href') ?? anchor.getAttributeNS(XLINK_NS, 'href');
  if (rawHref === null) {
    return false;
  }
  const trimmed = rawHref.trim();
  if (trimmed === '' || trimmed.startsWith('#')) {
    return false;
  }
  let url;
  let pageUrl;
  try {
    url = new URL(trimmed, anchor.baseURI);
    pageUrl = new URL(pageHref);
  } catch {
    return false;
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    return false;
  }
  if (
    url.hash !== '' &&
    url.origin === pageUrl.origin &&
    url.pathname === pageUrl.pathname &&
    url.search === pageUrl.search
  ) {
    return false;
  }
  return true;
}

function installOpenLinksInNewTab(win, isTabGrouped) {
  win.addEventListener(
    'click',
    (event) => {
      if (!isTabGrouped()) {
        return;
      }
      const anchor = findAnchor(event);
      if (!anchor || !shouldForceNewTab(anchor, win.location.href)) {
        return;
      }

      // Stop SPA routers from replacing the current tab while leaving the click
      // uncanceled so Chrome runs native _blank navigation (preserving Referer,
      // cookies, download detection, and foreground focus).
      const prevTarget = anchor.getAttribute('target');
      anchor.setAttribute('target', '_blank');
      event.stopImmediatePropagation();

      // Restore in a macrotask; a microtask runs before Chrome's anchor default
      // action reads `target`.
      win.setTimeout(() => {
        if (prevTarget === null) {
          anchor.removeAttribute('target');
        } else {
          anchor.setAttribute('target', prevTarget);
        }
      }, 0);
    },
    { capture: true },
  );
}

// A content script cannot read its tab's group: the service worker answers
// once per frame and sends the same message when the tab joins or leaves a
// group (tab_grouped.mjs). It listens before it asks, so no change is missed.
function trackTabGrouped(runtime) {
  let grouped = false;
  const setGrouped = (message) => {
    grouped = message.grouped;
  };
  runtime.onMessage.addListener(setGrouped);
  void runtime.sendMessage({}).then(setGrouped);
  return () => grouped;
}

if (typeof window !== 'undefined') {
  installOpenLinksInNewTab(window, trackTabGrouped(chrome.runtime));
}

if (typeof module !== 'undefined') {
  module.exports = { findAnchor, shouldForceNewTab, installOpenLinksInNewTab, trackTabGrouped };
}
