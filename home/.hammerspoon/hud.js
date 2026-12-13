// Page script for hud.html (inlined into the webview by panel.lua).

function rowSearchText(row) {
  return [
    row.title,
    ...(row.tags || []).map((tag) => tag.text),
    row.emblem?.text,
    row.status?.text,
    row.app,
    row.detail,
  ]
    .filter(Boolean)
    .join(' ')
    .toLowerCase();
}

function filterRows(rows, query) {
  const tokens = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
  if (tokens.length === 0) return rows;
  return rows.filter((row) => {
    const haystack = rowSearchText(row);
    return tokens.every((tok) => haystack.includes(tok));
  });
}

const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function clockText(now) {
  const pad = (n) => String(n).padStart(2, '0');
  return {
    date: `${DAYS[now.getDay()]} ${now.getDate()} ${MONTHS[now.getMonth()]}`,
    time: `${pad(now.getHours())}:${pad(now.getMinutes())}`,
  };
}

function initHud(doc, win) {
  const shell = doc.getElementById('shell');
  const railEl = doc.getElementById('rail');
  const paneEl = doc.getElementById('pane');
  const paneTitleEl = doc.getElementById('pane-title');
  const paneSearchEl = doc.getElementById('pane-search');
  const paneHintEl = doc.getElementById('pane-hint');
  const paneBodyEl = doc.getElementById('pane-body');
  const paneFooterEl = doc.getElementById('pane-footer');
  const clockDateEl = doc.getElementById('clock-date');
  const clockTimeEl = doc.getElementById('clock-time');

  const state = {
    rail: [],
    panes: {},
    switchMode: null,
    searchOrigin: null,
    tile: -1,
    selected: -1,
  };
  const iconCache = {};
  let tileEls = [];

  const iconSrc = (key) => key && iconCache[key];
  // A Tile's or a Row's app icon: the native one once it is here.
  const appIconSrc = (item) => iconSrc(item.icon) || iconSrc(item.fallbackIcon);
  function iconImg(className, src) {
    const img = doc.createElement('img');
    img.className = className;
    img.src = src;
    img.alt = '';
    img.draggable = false;
    return img;
  }
  // A symbol: a mask that takes the colour of the text beside it.
  function symbolMask(className, key) {
    const el = doc.createElement('span');
    el.className = `${className} symbol`;
    el.style.webkitMaskImage = `url(${iconSrc(key)})`;
    return el;
  }
  // An app's icon where the Tile has one; else its symbol.
  function tileIcon(tile) {
    const src = appIconSrc(tile);
    return src ? iconImg('tile-icon', src) : symbolMask('tile-icon', tile.symbol);
  }

  // Hover stays disarmed after render() until the pointer moves by a few
  // pixels, so a panel appearing under a stationary cursor never flips or
  // clears the pane on WebKit's synthetic enter/move events. In switchMode
  // (⌘⇥ / ⌘`), hover is ignored altogether.
  const HOVER_MOVE_PX = 4;
  let hoverArmed = false;
  let hoverOrigin = null;

  doc.addEventListener(
    'mousemove',
    (e) => {
      if (state.switchMode || hoverArmed) return;
      if (!hoverOrigin) {
        hoverOrigin = { x: e.clientX, y: e.clientY };
        return;
      }
      if (Math.hypot(e.clientX - hoverOrigin.x, e.clientY - hoverOrigin.y) >= HOVER_MOVE_PX) {
        hoverArmed = true;
      }
    },
    true,
  );

  shell.addEventListener('mousedown', (e) => {
    if (state.searchOrigin && e.target !== paneSearchEl) {
      e.preventDefault();
    }
  });

  function send(message) {
    win.webkit.messageHandlers.hud.postMessage(message);
  }

  function activePane() {
    return state.rail[state.tile]?.pane ?? null;
  }

  function paneRows() {
    const pane = state.panes[activePane()];
    if (pane?.kind !== 'list') return [];
    return filterRows(pane.rows || [], paneSearchEl.value);
  }

  function firstEnabled(rows, preferred) {
    if (rows.length === 0) return -1;
    if (preferred >= 0 && preferred < rows.length && !rows[preferred].disabled) {
      return preferred;
    }
    return rows.findIndex((r) => !r.disabled);
  }

  function selectRow(idx) {
    const rows = paneRows();
    if (rows.length === 0 || idx < 0 || idx >= rows.length || rows[idx].disabled) {
      state.selected = -1;
      return;
    }
    state.selected = idx;
    const els = paneBodyEl.querySelectorAll('.row');
    els.forEach((el, j) => {
      el.classList.toggle('selected', j === state.selected);
    });
    if (els[state.selected]) {
      els[state.selected].scrollIntoView({ block: 'nearest' });
    }
  }

  function pickRow(idx) {
    const row = paneRows()[idx];
    if (row && !row.disabled) {
      send({ action: 'pick', pane: activePane(), id: row.id });
    }
  }

  function activate() {
    const tile = state.rail[state.tile];
    if (tile?.pane) {
      pickRow(state.selected);
    } else if (tile?.actionId) {
      send({ action: 'run', id: tile.actionId });
    }
  }

  // ⌘ came up in a hold-to-switch: Lua is told what is selected, if
  // anything, and decides what that brings forward.
  function commit() {
    const row = paneRows()[state.selected];
    send({ action: 'commit', pane: activePane(), id: row && !row.disabled ? row.id : null });
  }

  function moveSelection(delta) {
    const rows = paneRows();
    const enabledCount = rows.filter((r) => !r.disabled).length;
    if (enabledCount === 0) return;
    let idx = state.selected;
    for (let step = 0; step < rows.length; step++) {
      idx = (idx + delta + rows.length) % rows.length;
      if (!rows[idx].disabled) {
        selectRow(idx);
        return;
      }
    }
  }

  function stopSearch() {
    state.searchOrigin = null;
    shell.classList.remove('searching');
    paneSearchEl.value = '';
    paneSearchEl.blur();
  }

  function renderHint() {
    const pane = state.panes[activePane()];
    if (state.searchOrigin) {
      paneHintEl.textContent = `${paneRows().length} / ${(pane.rows || []).length}`;
    } else if (state.switchMode) {
      paneHintEl.textContent = `${state.switchMode} · s search · release ⌘`;
    } else {
      paneHintEl.textContent = pane.hint || '';
    }
  }

  function startSearch() {
    state.switchMode = null;
    shell.classList.remove('switching');
    const pane = state.panes[activePane()];
    if (!pane) return;
    if (pane.kind === 'list') {
      state.searchOrigin = { selected: state.selected, scrollTop: paneBodyEl.scrollTop };
      shell.classList.add('searching');
      paneSearchEl.placeholder = `Search ${pane.searchTitle}…`;
      paneSearchEl.focus();
      // The header Search brings back takes its height from the body: scroll the selection back into view.
      selectRow(state.selected);
    }
    renderHint();
  }

  function buildKeys(text) {
    const wrap = doc.createElement('div');
    wrap.className = 'sc-keys';
    text.split(' / ').forEach((part, idx) => {
      if (idx > 0) {
        const sep = doc.createElement('span');
        sep.className = 'sc-sep';
        sep.textContent = '/';
        wrap.append(sep);
      }
      const kbd = doc.createElement('kbd');
      kbd.textContent = part;
      wrap.append(kbd);
    });
    return wrap;
  }

  function renderRows(preferred) {
    const paneId = activePane();
    const pane = state.panes[paneId];
    const rows = paneRows();
    if (rows.length === 0) {
      state.selected = -1;
      const empty = doc.createElement('div');
      empty.className = 'empty';
      empty.textContent = paneSearchEl.value.trim() !== '' ? 'No matches' : pane.empty || 'Nothing here';
      paneBodyEl.replaceChildren(empty);
      return;
    }

    const showIcons = rows.some((r) => appIconSrc(r) || r.emblem);
    const nodes = rows.map((row, i) => {
      const el = doc.createElement('div');
      el.className = `row${row.disabled ? ' disabled' : ''}`;
      if (showIcons) {
        const slot = doc.createElement('span');
        slot.className = 'row-icon-slot';
        const src = appIconSrc(row);
        if (src) slot.append(iconImg('row-icon', src));
        if (row.emblem) {
          const emblem = doc.createElement('span');
          emblem.className = 'row-emblem';
          emblem.textContent = [...row.emblem.text][0];
          emblem.style.background = row.emblem.color;
          emblem.style.color = row.emblem.ink;
          const clip = doc.createElement('span');
          clip.className = 'row-emblem-clip';
          clip.append(emblem);
          slot.append(clip);
        }
        el.append(slot);
      }
      const main = doc.createElement('div');
      main.className = 'row-main';
      const title = doc.createElement('div');
      title.className = 'row-title';
      title.textContent = row.title;
      main.append(title);

      const rowTags = row.tags || [];
      if (rowTags.length > 0 || row.detail) {
        const meta = doc.createElement('div');
        meta.className = 'row-meta';
        const addSep = () => {
          const sep = doc.createElement('span');
          sep.className = 'row-sep';
          sep.textContent = '·';
          meta.append(sep);
        };
        rowTags.forEach((tag, idx) => {
          if (idx > 0) addSep();
          const tagEl = doc.createElement('span');
          tagEl.className = 'row-tag';
          tagEl.textContent = tag.text;
          meta.append(tagEl);
        });
        if (row.detail) {
          if (rowTags.length > 0) addSep();
          const detail = doc.createElement('span');
          detail.className = 'row-detail';
          detail.textContent = row.detail;
          meta.append(detail);
        }
        main.append(meta);
      }
      el.append(main);
      if (row.status) {
        const tone = row.status.tone ? ` ${row.status.tone}` : '';
        el.append(symbolMask(`row-status${tone}`, row.status.symbol));
      }
      if (row.badge) {
        const kbd = doc.createElement('kbd');
        kbd.textContent = row.badge;
        el.append(kbd);
      }
      if (!row.disabled) {
        el.addEventListener('mousemove', () => {
          if (state.switchMode || !hoverArmed) return;
          if (i !== state.selected) selectRow(i);
        });
        el.addEventListener('click', () => {
          send({ action: 'pick', pane: paneId, id: row.id });
        });
      }
      return el;
    });
    paneBodyEl.replaceChildren(...nodes);
    paneBodyEl.scrollTop = 0;
    selectRow(firstEnabled(rows, preferred));
  }

  function renderPane(paneId) {
    if (paneId === null) {
      state.selected = -1;
      paneEl.classList.add('hidden');
      return;
    }
    const pane = state.panes[paneId];
    if (!pane) throw new Error(`rail tile names pane "${paneId}", which the payload does not carry`);
    paneEl.classList.remove('hidden');
    paneTitleEl.textContent = pane.title || '';
    paneFooterEl.textContent = pane.footer || '';
    paneFooterEl.classList.toggle('hidden', !pane.footer);
    renderHint();

    if (pane.kind === 'shortcuts') {
      state.selected = -1;
      const nodes = (pane.groups || []).map((group) => {
        const section = doc.createElement('div');
        section.className = 'sc-group';
        const name = doc.createElement('div');
        name.className = 'sc-group-name';
        name.textContent = group.name;
        section.append(name);
        group.items.forEach((item) => {
          const row = doc.createElement('div');
          row.className = 'sc-row';
          const desc = doc.createElement('div');
          desc.className = 'sc-desc';
          desc.textContent = item.desc;
          row.append(buildKeys(item.keys), desc);
          section.append(row);
        });
        return section;
      });
      paneBodyEl.replaceChildren(...nodes);
      paneBodyEl.scrollTop = 0;
      return;
    }

    renderRows(typeof pane.selected === 'number' ? pane.selected : 0);
  }

  function selectTile(i, force = false) {
    if (i === state.tile && !force) return;
    tileEls[state.tile]?.classList.remove('active');
    tileEls[i]?.classList.add('active');
    state.tile = i;
    renderPane(activePane());
  }

  function openTile(i) {
    selectTile(i);
    if (!state.rail[i].pane) activate();
  }

  function renderRowsAt(selected, scrollTop) {
    renderRows(selected);
    paneBodyEl.scrollTop = scrollTop;
  }

  function leaveSearch() {
    const { selected, scrollTop } = state.searchOrigin;
    stopSearch();
    renderRowsAt(selected, scrollTop);
    renderHint();
  }

  function renderRail() {
    tileEls = state.rail.map((tile, i) => {
      const el = doc.createElement('div');
      el.className = tile.groupStart ? 'tile group-start' : 'tile';
      el.append(tileIcon(tile));

      const text = doc.createElement('div');
      text.className = 'tile-text';
      const title = doc.createElement('div');
      title.className = 'tile-title';
      title.textContent = tile.title;
      text.append(title);
      if (tile.sub) {
        const sub = doc.createElement('div');
        sub.className = 'tile-sub';
        sub.textContent = tile.sub;
        text.append(sub);
      }
      el.append(text);

      if (tile.badge !== undefined && tile.badge !== '') {
        const badge = doc.createElement('span');
        badge.className = `badge${tile.badgeTone ? ` ${tile.badgeTone}` : ''}`;
        badge.textContent = String(tile.badge);
        el.append(badge);
      }

      el.addEventListener('mousemove', () => {
        if (state.switchMode || state.searchOrigin || !hoverArmed) return;
        selectTile(i);
      });
      el.addEventListener('click', () => {
        if (state.searchOrigin) {
          leaveSearch();
          openTile(i);
        } else {
          selectTile(i);
          activate();
        }
      });
      return el;
    });
    railEl.replaceChildren(...tileEls);
  }

  let clockTimer = null;
  function tickClock() {
    const now = new win.Date();
    const { date, time } = clockText(now);
    clockDateEl.textContent = date;
    clockTimeEl.textContent = time;
    win.clearTimeout(clockTimer);
    clockTimer = win.setTimeout(tickClock, 60000 - (now.getSeconds() * 1000 + now.getMilliseconds()));
  }

  function render(data) {
    for (const [name, val] of Object.entries(data.colors)) {
      doc.documentElement.style.setProperty(`--${name}`, val);
    }
    for (const [name, px] of Object.entries(data.sizes)) {
      doc.documentElement.style.setProperty(`--${name}`, `${px}px`);
    }
    if (data.icons) {
      Object.assign(iconCache, data.icons);
    }
    state.rail = data.rail || [];
    state.panes = data.panes || {};
    state.switchMode = data.switchMode || null;
    stopSearch();
    hoverArmed = false;
    hoverOrigin = null;
    shell.classList.toggle('switching', Boolean(state.switchMode));
    tickClock();
    renderRail();
    const first = state.rail.findIndex((t) => t.pane === data.activePane);
    selectTile(first, true);
    return { rail: state.rail.length, pane: activePane() };
  }

  function setIcons(icons) {
    Object.assign(iconCache, icons);
    renderRail();
    tileEls[state.tile]?.classList.add('active');
    const pane = state.panes[activePane()];
    if (pane?.kind === 'list') renderRowsAt(state.selected, paneBodyEl.scrollTop);
  }

  function whenPainted(opening) {
    win.requestAnimationFrame(() => win.requestAnimationFrame(() => send({ action: 'painted', opening })));
  }

  function cycleTile(delta) {
    const n = state.rail.length;
    if (n === 0) return;
    selectTile(state.tile === -1 ? (delta > 0 ? 0 : n - 1) : (state.tile + delta + n) % n);
  }

  paneSearchEl.addEventListener('input', () => {
    renderRows(0);
    renderHint();
  });

  const moves = {
    ArrowUp: -1,
    ArrowDown: 1,
    'ctrl+p': -1,
    'ctrl+n': 1,
    Tab: 1,
    'shift+Tab': -1,
  };

  doc.addEventListener('keydown', (e) => {
    const key = (e.ctrlKey ? 'ctrl+' : '') + (e.shiftKey ? 'shift+' : '') + e.key;
    const move = moves[key] ?? moves[e.key];
    const bare = !e.ctrlKey && !e.metaKey && !e.altKey;
    const lower = e.key.length === 1 ? e.key.toLowerCase() : e.key;
    // Ctrl-M as in a terminal, where it is Return.
    const enter = e.key === 'Enter' || key === 'ctrl+m';

    if (state.searchOrigin) {
      if (move !== undefined) {
        moveSelection(move);
        e.preventDefault();
      } else if (enter) {
        pickRow(state.selected);
        e.preventDefault();
      } else if (e.key === 'Escape') {
        leaveSearch();
        e.preventDefault();
      }
      return;
    }

    if (move !== undefined || (bare && (lower === 'j' || lower === 'k'))) {
      const delta = move !== undefined ? move : lower === 'j' ? 1 : -1;
      const pane = state.panes[activePane()];
      if (pane && pane.kind === 'shortcuts') {
        paneBodyEl.scrollBy({ top: delta * 40 });
      } else {
        moveSelection(delta);
      }
    } else if (e.key === 'ArrowRight' || (bare && lower === 'l')) {
      cycleTile(-1);
    } else if (e.key === 'ArrowLeft' || (bare && lower === 'h')) {
      cycleTile(1);
    } else if (enter || (bare && e.key === ' ')) {
      activate();
    } else if (e.key === 'Escape' || (bare && lower === 'q')) {
      send({ action: 'cancel' });
    } else if (bare && lower === 's' && state.panes[activePane()]?.kind === 'list') {
      startSearch();
    } else if (bare && lower >= '1' && lower <= '9') {
      pickRow(Number(lower) - 1);
    } else if (bare) {
      const lookup = lower === '?' ? '/' : lower;
      const quick = state.rail.find((t) => t.quick && t.quick.key === lookup);
      const i = state.rail.findIndex((t) => t.key === lookup);
      if (quick) {
        send({ action: 'run', id: quick.quick.action });
      } else if (i === -1) {
        return;
      } else {
        openTile(i);
      }
    } else {
      return;
    }
    e.preventDefault();
  });

  return { render, setIcons, whenPainted, moveSelection, commit, startSearch };
}

if (typeof document !== 'undefined' && typeof window !== 'undefined') {
  Object.assign(window, initHud(document, window));
}

if (typeof module !== 'undefined') {
  module.exports = { clockText, filterRows, initHud };
}
