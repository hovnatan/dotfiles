// Window sets: the tabs a named window opens with, kept as bookmarks.
//
//   Bookmarks bar / Windows / gsuite / <a bookmark per tab, in order>
//
// Loading `gsuite` puts the folder's pages in a window in place of its tabs, and
// names it. Opening it brings forward the window of that name, or loads it in a
// new one.
export const SETS_FOLDER = 'Windows';

const BLANK_TAB_RE = /^(chrome:\/\/newtab\/?|chrome:\/\/new-tab-page\/?|about:blank)?$/;
const NO_TAB_RE = /no tab with id/i;

const isFolder = (node) => node.url === undefined;

function refuseNested(folder) {
  const nested = folder.children.find(isFolder);
  if (nested) {
    throw new Error(`"${folder.title}" has a folder in it, "${nested.title}": a set holds bookmarks alone`);
  }
}

// `names` is window_names.mjs's.
export function createWindowSets(chromeApi, names) {
  const { bookmarks, tabs, windows } = chromeApi;

  // A profile that syncs may have two bookmarks bars, the account's and this
  // device's. A new Windows folder goes in the one that syncs.
  async function findRoot() {
    const [tree] = await bookmarks.getTree();
    const bars = tree.children.filter((node) => node.folderType === 'bookmarks-bar');
    if (bars.length === 0) {
      throw new Error('Chrome has no bookmarks bar folder');
    }
    const roots = bars.flatMap((bar) => bar.children.filter((node) => isFolder(node) && node.title === SETS_FOLDER));
    if (roots.length > 1) {
      throw new Error(`${roots.length} folders named "${SETS_FOLDER}" on the bookmarks bar: merge them into one`);
    }
    return { root: roots[0], bar: bars.find((bar) => bar.syncing) ?? bars[0] };
  }

  // The folders with their names alone, so that one that is no set does not
  // keep the others from being listed.
  async function list() {
    const { root } = await findRoot();
    return (root?.children ?? []).filter(isFolder).map((folder) => ({
      id: folder.id,
      name: folder.title.trim(),
      count: folder.children.filter((node) => !isFolder(node)).length,
    }));
  }

  // This profile's windows that have a name: id -> name.
  async function openNames() {
    const [named, open] = await Promise.all([names.read(), windows.getAll({ windowTypes: ['normal'] })]);
    return new Map(open.filter((win) => named.has(win.id)).map((win) => [win.id, named.get(win.id)]));
  }

  async function readSet(setId) {
    const [folder] = await bookmarks.getSubTree(setId);
    refuseNested(folder);
    const set = { name: folder.title.trim(), urls: folder.children.map((bookmark) => bookmark.url) };
    if (set.name === '') {
      throw new Error('This folder has no name to give the window');
    }
    if (set.urls.length === 0) {
      throw new Error(`"${set.name}" has no bookmarks in it`);
    }
    return set;
  }

  // The old tabs go last, once the pages are in and the window has its name:
  // where either fails, the window is left as it was.
  async function load(setId, windowId) {
    const set = await readSet(setId);
    const old = await tabs.query({ windowId });
    const added = [];
    try {
      for (const url of set.urls) {
        added.push((await tabs.create({ windowId, url, active: added.length === 0 })).id);
      }
      await names.set(windowId, set.name);
    } catch (err) {
      for (const id of added) {
        try {
          await tabs.remove([id]);
        } catch (cleanupErr) {
          if (!NO_TAB_RE.test(String(cleanupErr))) {
            console.error('HUD Windows: rollback could not remove tab:', cleanupErr);
          }
        }
      }
      throw err;
    }
    await tabs.remove(old.map((tab) => tab.id));
  }

  async function open(setId) {
    const set = await readSet(setId);
    const found = [...(await openNames())].find(([, name]) => name === set.name);
    if (found) {
      await windows.update(found[0], { focused: true });
      return;
    }
    const win = await windows.create({ url: set.urls, focused: true });
    await names.set(win.id, set.name);
  }

  // The window's tabs as the set `name`, in place of what the set had. The
  // window is named before any bookmark changes, and the new bookmarks are all
  // in before an old one goes.
  async function save(windowId, rawName) {
    const name = rawName.trim();
    if (name === '') {
      throw new Error('A set needs a name');
    }
    const pages = (await tabs.query({ windowId }))
      .map((tab) => ({ title: tab.title ?? '', url: tab.pendingUrl || tab.url }))
      .filter((page) => Boolean(page.url) && !BLANK_TAB_RE.test(page.url));
    if (pages.length === 0) {
      throw new Error('This window has no pages to save');
    }

    const { root, bar } = await findRoot();
    const same = (root?.children ?? []).filter((node) => isFolder(node) && node.title.trim() === name);
    if (same.length > 1) {
      throw new Error(`${same.length} folders named "${name}" in "${SETS_FOLDER}": rename or delete one`);
    }
    if (same.length === 1) {
      refuseNested(same[0]);
    }
    await names.set(windowId, name);
    const parentId = (root ?? (await bookmarks.create({ parentId: bar.id, title: SETS_FOLDER }))).id;
    const createdFolder = same.length === 0;
    const folder = same[0] ?? (await bookmarks.create({ parentId, title: name }));
    const created = [];
    try {
      for (const page of pages) {
        created.push((await bookmarks.create({ parentId: folder.id, ...page })).id);
      }
    } catch (err) {
      for (const id of created.reverse()) {
        await bookmarks.remove(id);
      }
      if (createdFolder) {
        await bookmarks.remove(folder.id);
      }
      throw err;
    }
    for (const old of folder.children ?? []) {
      await bookmarks.remove(old.id);
    }
  }

  return { list, openNames, load, open, save };
}
